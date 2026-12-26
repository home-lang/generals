// Stacks Realtime Engine for Generals Online (Home Runtime)
// Follows ~/Code/stacks/storage/framework/core/realtime patterns:
// - Public, Private, and Presence channels (`channel(name).public/private/presence`)
// - Monotonic per-channel Replay Buffer (`recordBroadcast`, `replaySince`) for zero-loss reconnect
// - Authenticated SSE broadcast stream (`createBroadcastResponse`) with heartbeats
// - Per-socket token-bucket rate limiting & client whispers (`client-*`)

const KNOWN_PREFIXES = ['private-', 'presence-'] as const;

export function stripPrefix(name: string): string {
  for (const p of KNOWN_PREFIXES) {
    if (name.startsWith(p)) return name.slice(p.length);
  }
  return name;
}

export interface BufferedMessage {
  seq: number;
  ts: number;
  channel: string;
  event: string;
  data: unknown;
}

export interface PresenceMember {
  id: string;
  name: string;
  faction: string;
  status: 'lobby' | 'staging' | 'playing' | 'spectating';
  roomCode: string | null;
  joinedAt: number;
}

export interface BroadcastHookPayload {
  channel: string;
  event: string;
  data: unknown;
  seq: number;
}

type BroadcastListener = (payload: BroadcastHookPayload) => void;

const encoder = new TextEncoder();
const SSE_CONNECTED = encoder.encode(': connected\n\n');
const SSE_HEARTBEAT = encoder.encode(': heartbeat\n\n');

export class StacksRealtimeHub {
  private lastIssued = 0;
  private maxPerChannel: number;
  private ttlMs: number;
  private buffers = new Map<string, { nextSeq: number; messages: BufferedMessage[] }>();
  private subscribers = new Map<string, Set<any>>();
  private presence = new Map<string, Map<string, PresenceMember>>();
  private hooks = new Set<BroadcastListener>();
  private rateBuckets = new Map<string, { tokens: number; lastRefill: number }>();

  constructor(opts?: { maxPerChannel?: number; ttlMs?: number }) {
    this.maxPerChannel = opts?.maxPerChannel ?? 120;
    this.ttlMs = opts?.ttlMs ?? 10 * 60_000;
  }

  private allocateSeq(ch: string): number {
    let state = this.buffers.get(ch);
    if (!state) {
      const start = Math.max(Date.now() * 1000, this.lastIssued + 1);
      state = { nextSeq: start, messages: [] };
      this.buffers.set(ch, state);
    }
    const seq = Math.max(state.nextSeq, this.lastIssued + 1);
    state.nextSeq = seq + 1;
    this.lastIssued = seq;
    return seq;
  }

  /** Fluent Stacks Channel handle: `hub.channel('lobby').presence('member_added', ...)` */
  channel(name: string) {
    const base = stripPrefix(name);
    return {
      public: (event: string, data?: unknown) => this.broadcast(base, event, data),
      private: (event: string, data?: unknown) => this.broadcast(`private-${base}`, event, data),
      presence: (event: string, data?: unknown) => this.broadcast(`presence-${base}`, event, data),
    };
  }

  subscribe(ws: any, ch: string): void {
    let set = this.subscribers.get(ch);
    if (!set) {
      set = new Set();
      this.subscribers.set(ch, set);
    }
    set.add(ws);
  }

  unsubscribe(ws: any, ch: string): void {
    const set = this.subscribers.get(ch);
    if (!set) return;
    set.delete(ws);
    if (set.size === 0) this.subscribers.delete(ch);
  }

  unsubscribeAll(ws: any): void {
    for (const [ch, set] of this.subscribers.entries()) {
      set.delete(ws);
      if (set.size === 0) this.subscribers.delete(ch);
    }
  }

  /** Presence management (Stacks `presence-*` channels) */
  joinPresence(channelName: string, member: PresenceMember): PresenceMember[] {
    const ch = `presence-${stripPrefix(channelName)}`;
    let map = this.presence.get(ch);
    if (!map) {
      map = new Map();
      this.presence.set(ch, map);
    }
    map.set(member.id, member);
    const members = [...map.values()];
    this.broadcast(ch, 'presence:member_added', { member, members });
    return members;
  }

  updatePresence(channelName: string, id: string, patch: Partial<PresenceMember>): void {
    const ch = `presence-${stripPrefix(channelName)}`;
    const map = this.presence.get(ch);
    if (!map) return;
    const cur = map.get(id);
    if (!cur) return;
    const updated = { ...cur, ...patch };
    map.set(id, updated);
    this.broadcast(ch, 'presence:updated', { member: updated, members: [...map.values()] });
  }

  leavePresence(channelName: string, id: string): void {
    const ch = `presence-${stripPrefix(channelName)}`;
    const map = this.presence.get(ch);
    if (!map || !map.has(id)) return;
    const removed = map.get(id)!;
    map.delete(id);
    if (map.size === 0) this.presence.delete(ch);
    this.broadcast(ch, 'presence:member_removed', { member: removed, members: map ? [...map.values()] : [] });
  }

  getPresence(channelName: string): PresenceMember[] {
    const ch = `presence-${stripPrefix(channelName)}`;
    const map = this.presence.get(ch);
    return map ? [...map.values()] : [];
  }

  /** Broadcast an event to a channel, record into monotonic replay buffer, and notify WS + SSE listeners */
  broadcast(ch: string, event: string, data: unknown, skipRecord = false): number {
    const seq = this.allocateSeq(ch);
    const ts = Date.now();
    if (!skipRecord) {
      const state = this.buffers.get(ch)!;
      state.messages.push({ seq, ts, channel: ch, event, data });
      if (state.messages.length > this.maxPerChannel) {
        state.messages.splice(0, state.messages.length - this.maxPerChannel);
      }
    }

    const envelope = JSON.stringify({ type: 'channel_event', channel: ch, event, data, seq });
    const subs = this.subscribers.get(ch);
    if (subs) {
      for (const ws of subs) {
        try {
          ws.send(envelope);
        } catch {
          subs.delete(ws);
        }
      }
    }

    const hookPayload: BroadcastHookPayload = { channel: ch, event, data, seq };
    for (const hook of this.hooks) {
      try {
        hook(hookPayload);
      } catch {
        // isolate subscriber errors
      }
    }
    return seq;
  }

  /** Stacks Replay Buffer catch-up: returns all non-expired messages on `ch` with `seq > sinceSeq`. */
  replaySince(ch: string, sinceSeq: number): BufferedMessage[] {
    const state = this.buffers.get(ch);
    if (!state) return [];
    const cutoff = Date.now() - this.ttlMs;
    // Lazy expiry eviction
    let firstValid = 0;
    while (firstValid < state.messages.length && state.messages[firstValid].ts < cutoff) {
      firstValid++;
    }
    if (firstValid > 0) state.messages.splice(0, firstValid);
    return state.messages.filter((m) => m.seq > sinceSeq);
  }

  /** Client Whisper (ephemeral peer-to-peer signal on a channel, e.g. tactical map pings) */
  whisper(ch: string, event: string, data: unknown, excludeWs?: any): void {
    const cleanEvent = event.startsWith('client-') ? event : `client-${event}`;
    const envelope = JSON.stringify({ type: 'whisper', channel: ch, event: cleanEvent, data });
    const subs = this.subscribers.get(ch);
    if (!subs) return;
    for (const ws of subs) {
      if (excludeWs && ws === excludeWs) continue;
      try {
        ws.send(envelope);
      } catch {
        subs.delete(ws);
      }
    }
  }

  /** Per-client token-bucket rate limiter (prevents command flood / spam) */
  allowMessage(clientId: string, burst = 60, refillPerSec = 40): boolean {
    const now = Date.now();
    let b = this.rateBuckets.get(clientId);
    if (!b) {
      b = { tokens: burst, lastRefill: now };
      this.rateBuckets.set(clientId, b);
    }
    const elapsed = (now - b.lastRefill) / 1000;
    b.tokens = Math.min(burst, b.tokens + elapsed * refillPerSec);
    b.lastRefill = now;
    if (b.tokens < 1) return false;
    b.tokens -= 1;
    return true;
  }

  clearRateBucket(clientId: string): void {
    this.rateBuckets.delete(clientId);
  }

  addBroadcastHook(fn: BroadcastListener): () => void {
    this.hooks.add(fn);
    return () => this.hooks.delete(fn);
  }

  /** Stacks SSE Broadcast Stream Response (`createBroadcastResponse` pattern from stacks/realtime/stream.ts)
   *  Supports `Last-Event-ID` / `since` monotonic replay catch-up and `retry: 2500` auto-reconnect
   *  so EventSource clients work cleanly on both buffered-flush (Home Runtime) and long-lived streams.
   */
  createBroadcastResponse(opts: {
    channels: readonly string[];
    initialEvent?: { event: string; data: unknown };
    lastEventId?: number;
    retryMs?: number;
    keepAlive?: boolean;
    heartbeatMs?: number;
    signal?: AbortSignal;
  }): Response {
    const wanted = new Set(opts.channels);
    const retryMs = opts.retryMs ?? 2500;
    const heartbeatMs = opts.heartbeatMs ?? 15_000;
    const lastId = Number.isFinite(opts.lastEventId) ? Number(opts.lastEventId) : 0;

    const frames: string[] = [`retry: ${retryMs}\n`, ': connected\n\n'];
    if (opts.initialEvent) {
      const seq = this.lastIssued;
      frames.push(
        `id: ${seq}\ndata: ${JSON.stringify({ channel: opts.channels[0], event: opts.initialEvent.event, data: opts.initialEvent.data, seq })}\n\n`
      );
    }
    if (lastId > 0) {
      for (const ch of opts.channels) {
        for (const msg of this.replaySince(ch, lastId)) {
          frames.push(`id: ${msg.seq}\ndata: ${JSON.stringify({ channel: msg.channel, event: msg.event, data: msg.data, seq: msg.seq })}\n\n`);
        }
      }
    }

    if (!opts.keepAlive) {
      return new Response(frames.join(''), {
        status: 200,
        headers: {
          'Content-Type': 'text/event-stream; charset=utf-8',
          'Cache-Control': 'no-cache, no-transform',
          'X-Powered-By': 'Stacks-Realtime/Home',
        },
      });
    }

    let detach: (() => void) | null = null;
    let hb: any = null;
    const cleanup = () => {
      if (detach) { detach(); detach = null; }
      if (hb) { clearInterval(hb); hb = null; }
    };

    const stream = new ReadableStream<Uint8Array>({
      start: (controller) => {
        for (const f of frames) controller.enqueue(encoder.encode(f));
        detach = this.addBroadcastHook((payload) => {
          if (!wanted.has(payload.channel)) return;
          try {
            controller.enqueue(encoder.encode(`id: ${payload.seq}\ndata: ${JSON.stringify(payload)}\n\n`));
          } catch {
            cleanup();
          }
        });
        hb = setInterval(() => {
          try {
            controller.enqueue(SSE_HEARTBEAT);
          } catch {
            cleanup();
          }
        }, heartbeatMs);
        if (opts.signal) {
          opts.signal.addEventListener('abort', () => {
            cleanup();
            try { controller.close(); } catch {}
          });
        }
      },
      cancel: () => cleanup(),
    });

    return new Response(stream, {
      status: 200,
      headers: {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache, no-transform',
        'Connection': 'keep-alive',
        'X-Powered-By': 'Stacks-Realtime/Home',
      },
    });
  }
}
