// C&C Generals: Zero Hour — Online Multiplayer Server powered by Home Runtime + Stacks Realtime
// Features:
// - Stacks Realtime Channels (`presence-lobby`, `presence-room.<CODE>`, `battle-feed`), Replay Buffer (`replaySince`),
//   Client Whispers (`client-ping` tactical map beacons), SSE Live Broadcasts (`/api/stream/lobby`), & Rate Limiting.
// - SQLite Persistent ELO Leaderboard & Match History (`bun:sqlite` via `GeneralsStore`).

import { readFileSync, existsSync } from 'node:fs';
import { extname, join, resolve } from 'node:path';
import {
  GeneralsMatchSim,
  type Difficulty,
  type Faction,
  type MapId,
  type MatchMode,
  type PlayerCommand,
  type PlayerSlotConfig,
} from './sim.ts';
import { StacksRealtimeHub } from './realtime.ts';
import { GeneralsStore } from './store.ts';

interface ClientMeta {
  clientId: string;
  name: string;
  faction: Faction;
  roomCode: string | null;
}

interface RoomMember {
  clientId: string;
  name: string;
  faction: Faction;
  team: number;
  spectator: boolean;
  ws: any;
}

interface GameRoom {
  code: string;
  name: string;
  hostId: string;
  mapId: MapId;
  difficulty: Difficulty;
  mode: MatchMode;
  status: 'lobby' | 'playing' | 'ended';
  members: Map<string, RoomMember>;
  sim: GeneralsMatchSim | null;
  chat: Array<{ from: string; text: string; ts: number }>;
  recorded: boolean;
  createdAt: number;
}

const MIME: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
};

const ROOT_DIR = resolve(import.meta.dir, '..');
const DOCS_DIR = join(ROOT_DIR, 'docs');
const CLIENT_DIR = join(ROOT_DIR, 'online', 'client');

function serveStatic(baseDir: string, relPath: string): Response {
  const clean = relPath.replace(/^\/+/, '').replace(/\.\./g, '');
  const full = join(baseDir, clean || 'index.html');
  if (!full.startsWith(baseDir) || !existsSync(full)) {
    return new Response('Not Found', { status: 404 });
  }
  try {
    const data = readFileSync(full);
    const mime = MIME[extname(full).toLowerCase()] || 'application/octet-stream';
    return new Response(data, {
      status: 200,
      headers: { 'Content-Type': mime, 'Cache-Control': 'no-cache' },
    });
  } catch {
    return new Response('Read Error', { status: 500 });
  }
}

function makeRoomCode(existing: Map<string, GameRoom>): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  for (let tries = 0; tries < 50; tries++) {
    let code = '';
    for (let i = 0; i < 4; i++) code += chars[Math.floor(Math.random() * chars.length)];
    if (!existing.has(code)) return code;
  }
  return String(Date.now()).slice(-4);
}

function sanitizeName(raw: unknown, fallback: string): string {
  const s = String(raw || '').trim().replace(/[^\w\s-]/g, '').slice(0, 18);
  return s || fallback;
}

function validFaction(v: unknown): Faction {
  return v === 'China' || v === 'GLA' ? v : 'USA';
}

function validMap(v: unknown): MapId {
  return v === 'rivers' || v === 'urban' || v === 'alpine' ? v : 'desert';
}

function validDifficulty(v: unknown): Difficulty {
  return v === 'Easy' || v === 'Hard' ? v : 'Normal';
}

function validMode(v: unknown): MatchMode {
  return v === 'pvp1v1' || v === 'ffa3' || v === 'coop2v1' ? v : 'solo';
}

export function startOnlineServer(
  port = Number(process.env.PORT || 4173),
  opts?: { dbPath?: string }
) {
  const startedAt = Date.now();
  const rooms = new Map<string, GameRoom>();
  const sockets = new Map<string, any>();
  const hub = new StacksRealtimeHub({ maxPerChannel: 120, ttlMs: 10 * 60_000 });
  const dbPath = opts?.dbPath ?? join(ROOT_DIR, 'online', 'data', 'generals.sqlite');
  const store = new GeneralsStore(dbPath);
  let clientSeq = 1;

  const listPublicRooms = () =>
    [...rooms.values()].map((r) => ({
      code: r.code,
      name: r.name,
      mapId: r.mapId,
      difficulty: r.difficulty,
      mode: r.mode,
      status: r.status,
      players: [...r.members.values()].filter((m) => !m.spectator).length,
      maxPlayers: r.mode === 'solo' ? 1 : r.mode === 'pvp1v1' ? 2 : 3,
      spectators: [...r.members.values()].filter((m) => m.spectator).length,
    }));

  const broadcastLobbySnapshot = () => {
    hub.channel('lobby').presence('rooms_updated', {
      rooms: listPublicRooms(),
      onlinePlayers: sockets.size,
      presence: hub.getPresence('lobby'),
    });
  };

  const emitBattleFeed = (text: string, kind: 'match' | 'power' | 'victory' = 'match') => {
    hub.channel('battle-feed').public('feed_entry', { text, kind, ts: Date.now() });
  };

  const send = (ws: any, payload: unknown) => {
    try {
      ws.send(JSON.stringify(payload));
    } catch {
      // socket closed
    }
  };

  const broadcastRoom = (room: GameRoom, payload: unknown) => {
    const raw = JSON.stringify(payload);
    for (const m of room.members.values()) {
      try {
        m.ws.send(raw);
      } catch {
        // socket closed
      }
    }
  };

  const roomInfoPayload = (room: GameRoom) => ({
    type: 'room_update',
    room: {
      code: room.code,
      name: room.name,
      hostId: room.hostId,
      mapId: room.mapId,
      difficulty: room.difficulty,
      mode: room.mode,
      status: room.status,
      members: [...room.members.values()].map((m) => ({
        id: m.clientId,
        name: m.name,
        faction: m.faction,
        team: m.team,
        spectator: m.spectator,
      })),
      chat: room.chat.slice(-20),
    },
  });

  const leaveCurrentRoom = (meta: ClientMeta, ws?: any) => {
    if (!meta.roomCode) return;
    const code = meta.roomCode;
    const room = rooms.get(code);
    meta.roomCode = null;
    if (ws) hub.unsubscribe(ws, `presence-room.${code}`);
    hub.leavePresence(`room.${code}`, meta.clientId);
    hub.updatePresence('lobby', meta.clientId, { status: 'lobby', roomCode: null });

    if (!room) return;
    room.members.delete(meta.clientId);
    if (room.members.size === 0) {
      rooms.delete(code);
      broadcastLobbySnapshot();
      return;
    }
    if (room.hostId === meta.clientId) {
      const nextHost = [...room.members.values()][0];
      if (nextHost) room.hostId = nextHost.clientId;
    }
    broadcastRoom(room, roomInfoPayload(room));
    broadcastLobbySnapshot();
  };

  const startRoomMatch = (room: GameRoom) => {
    const humans = [...room.members.values()].filter((m) => !m.spectator);
    if (humans.length === 0) return;

    const slots: PlayerSlotConfig[] = [];
    const usedFactions = new Set<Faction>();

    humans.forEach((h, i) => {
      usedFactions.add(h.faction);
      const team = room.mode === 'coop2v1' ? 1 : i + 1;
      h.team = team;
      slots.push({ id: h.clientId, name: h.name, faction: h.faction, team, isAI: false });
      hub.updatePresence('lobby', h.clientId, { status: 'playing', roomCode: room.code });
    });

    const pickUnusedFaction = (): Faction => {
      for (const f of ['China', 'GLA', 'USA'] as Faction[]) {
        if (!usedFactions.has(f)) {
          usedFactions.add(f);
          return f;
        }
      }
      return 'China';
    };

    const targetTotal = room.mode === 'pvp1v1' ? 2 : 3;
    let aiIdx = 1;
    while (slots.length < targetTotal) {
      const fac = pickUnusedFaction();
      const team = room.mode === 'coop2v1' ? 2 : slots.length + 1;
      slots.push({
        id: `ai_${aiIdx++}`,
        name: `${fac} AI (${room.difficulty})`,
        faction: fac,
        team,
        isAI: true,
      });
    }

    room.sim = new GeneralsMatchSim(room.mapId, room.difficulty, room.mode, slots);
    room.status = 'playing';
    room.recorded = false;
    broadcastRoom(room, roomInfoPayload(room));
    broadcastRoom(room, { type: 'match_started', state: room.sim.getSnapshot() });
    broadcastLobbySnapshot();
    emitBattleFeed(`${room.name} [${room.code}] launched on ${room.mapId.toUpperCase()} (${room.mode.toUpperCase()})`, 'match');
  };

  // Authoritative 20Hz simulation loop across all active rooms
  const TICK_MS = 50;
  const loop = setInterval(() => {
    for (const room of rooms.values()) {
      if (room.status !== 'playing' || !room.sim) continue;
      room.sim.step(TICK_MS / 1000);
      const snap = room.sim.getSnapshot();
      broadcastRoom(room, { type: 'state', state: snap });

      if (snap.winnerTeam !== null && !room.recorded) {
        room.recorded = true;
        room.status = 'ended';
        const matchId = store.recordMatch({
          roomCode: room.code,
          mapId: room.mapId,
          mode: room.mode,
          difficulty: room.difficulty,
          winnerName: snap.winnerName || 'Draw',
          durationSec: snap.time,
          players: snap.players.map((p) => ({
            name: p.name,
            faction: p.faction,
            isAI: p.isAI,
            kills: p.kills,
            losses: p.losses,
            flanks: p.flanks,
            razed: p.razed,
            won: p.team === snap.winnerTeam,
          })),
        });
        broadcastRoom(room, roomInfoPayload(room));
        broadcastLobbySnapshot();
        emitBattleFeed(
          `${snap.winnerName || 'Commander'} won ${room.mapId.toUpperCase()} (${room.mode.toUpperCase()}) in ${Math.round(snap.time)}s [#${matchId}]`,
          'victory'
        );
        hub.channel('lobby').presence('leaderboard_updated', {
          leaderboard: store.getLeaderboard(12),
          recentMatches: store.getRecentMatches(8),
        });
      }
    }
  }, TICK_MS);

  const server = Bun.serve<ClientMeta>({
    port,
    fetch(req, srv) {
      const url = new URL(req.url);
      const pathname = url.pathname;

      if (pathname === '/ws') {
        const clientId = `p${clientSeq++}`;
        const ok = srv.upgrade(req, {
          data: { clientId, name: `Commander ${clientSeq - 1}`, faction: 'USA', roomCode: null },
        });
        if (ok) return;
        return new Response('WebSocket upgrade failed', { status: 400 });
      }

      if (pathname === '/api/health') {
        return Response.json({
          ok: true,
          game: 'Generals Zero Hour Online',
          runtime: 'Home Runtime',
          realtime: 'Stacks Realtime Channels + Replay Buffer + SSE',
          rooms: rooms.size,
          onlinePlayers: sockets.size,
          uptimeSec: Math.floor((Date.now() - startedAt) / 1000),
        });
      }

      if (pathname === '/api/rooms') {
        return Response.json({
          rooms: listPublicRooms(),
          presence: hub.getPresence('lobby'),
        });
      }

      if (pathname === '/api/leaderboard') {
        return Response.json({ leaderboard: store.getLeaderboard(15) });
      }

      if (pathname === '/api/matches') {
        return Response.json({ matches: store.getRecentMatches(12) });
      }

      // Stacks Realtime Replay Buffer HTTP endpoint: GET /api/replay/:channel?since=SEQ
      if (pathname.startsWith('/api/replay/')) {
        const ch = decodeURIComponent(pathname.slice('/api/replay/'.length));
        const since = Number(url.searchParams.get('since') || '0');
        return Response.json({
          channel: ch,
          since,
          messages: hub.replaySince(ch, Number.isFinite(since) ? since : 0),
        });
      }

      // Stacks Realtime SSE live broadcast stream for marketing site + lobby!
      if (pathname === '/api/stream/lobby') {
        const lastEventId = Number(req.headers.get('last-event-id') || url.searchParams.get('since') || '0');
        return hub.createBroadcastResponse({
          channels: ['presence-lobby', 'battle-feed'],
          lastEventId,
          initialEvent: {
            event: 'snapshot',
            data: {
              rooms: listPublicRooms(),
              onlinePlayers: sockets.size,
              presence: hub.getPresence('lobby'),
              feed: hub.replaySince('battle-feed', 0).slice(-8).map((m) => m.data),
              leaderboard: store.getLeaderboard(8),
            },
          },
          signal: req.signal,
        });
      }

      // Online Web RTS Client routes
      if (pathname === '/play' || pathname === '/play/') {
        return serveStatic(CLIENT_DIR, 'index.html');
      }
      if (pathname.startsWith('/play/')) {
        return serveStatic(CLIENT_DIR, pathname.slice('/play/'.length));
      }

      // Marketing site routes (docs/)
      if (pathname === '/' || pathname === '/index.html') {
        return serveStatic(DOCS_DIR, 'index.html');
      }
      return serveStatic(DOCS_DIR, pathname);
    },
    websocket: {
      open(ws) {
        const meta = ws.data;
        sockets.set(meta.clientId, ws);
        hub.subscribe(ws, 'presence-lobby');
        hub.subscribe(ws, 'battle-feed');
        const presence = hub.joinPresence('lobby', {
          id: meta.clientId,
          name: meta.name,
          faction: meta.faction,
          status: 'lobby',
          roomCode: null,
          joinedAt: Date.now(),
        });
        send(ws, {
          type: 'welcome',
          clientId: meta.clientId,
          runtime: 'Home Runtime',
          realtime: 'Stacks Realtime',
          rooms: listPublicRooms(),
          presence,
          leaderboard: store.getLeaderboard(12),
          recentMatches: store.getRecentMatches(8),
          feed: hub.replaySince('battle-feed', 0).slice(-10).map((m) => m.data),
        });
      },
      message(ws, raw) {
        const meta = ws.data;
        if (!hub.allowMessage(meta.clientId)) {
          send(ws, { type: 'error', message: 'Rate limit exceeded. Slow down commands.' });
          return;
        }
        let msg: any;
        try {
          msg = JSON.parse(String(raw));
        } catch {
          return;
        }

        switch (msg.type) {
          case 'ping':
            send(ws, { type: 'pong', t: msg.t });
            break;

          case 'identify': {
            meta.name = sanitizeName(msg.playerName, meta.name);
            if (msg.faction) meta.faction = validFaction(msg.faction);
            hub.updatePresence('lobby', meta.clientId, { name: meta.name, faction: meta.faction });
            break;
          }

          case 'list_rooms':
            send(ws, {
              type: 'rooms',
              rooms: listPublicRooms(),
              presence: hub.getPresence('lobby'),
              leaderboard: store.getLeaderboard(12),
              recentMatches: store.getRecentMatches(8),
            });
            break;

          // Stacks Replay Buffer catch-up on reconnect!
          case 'resume': {
            const ch = String(msg.channel || 'battle-feed');
            const since = Number(msg.since || 0);
            const missed = hub.replaySince(ch, Number.isFinite(since) ? since : 0);
            send(ws, { type: 'replay', channel: ch, messages: missed });
            break;
          }

          // Stacks Client Whisper (tactical map pings: Alt+Click or [P] ping!)
          case 'whisper': {
            if (!meta.roomCode) return;
            const roomCh = `presence-room.${meta.roomCode}`;
            const eventName = String(msg.event || 'client-ping');
            const payload = {
              from: meta.name,
              fromId: meta.clientId,
              x: Number(msg.x || 0),
              y: Number(msg.y || 0),
              label: String(msg.label || 'PING').slice(0, 16),
              ts: Date.now(),
            };
            // Deliver to everyone in the room including sender so all teammates see the beacon
            hub.whisper(roomCh, eventName, payload);
            break;
          }

          case 'create_room': {
            leaveCurrentRoom(meta, ws);
            meta.name = sanitizeName(msg.playerName, meta.name);
            const code = makeRoomCode(rooms);
            const mode = validMode(msg.mode);
            const faction = validFaction(msg.faction);
            meta.faction = faction;
            const room: GameRoom = {
              code,
              name: sanitizeName(msg.roomName, `${meta.name}'s Skirmish`),
              hostId: meta.clientId,
              mapId: validMap(msg.mapId),
              difficulty: validDifficulty(msg.difficulty),
              mode,
              status: 'lobby',
              members: new Map(),
              sim: null,
              chat: [{ from: 'SYSTEM', text: `Room ${code} created on Home Runtime + Stacks Realtime.`, ts: Date.now() }],
              recorded: false,
              createdAt: Date.now(),
            };
            room.members.set(meta.clientId, {
              clientId: meta.clientId,
              name: meta.name,
              faction,
              team: 1,
              spectator: false,
              ws,
            });
            rooms.set(code, room);
            meta.roomCode = code;
            hub.subscribe(ws, `presence-room.${code}`);
            hub.joinPresence(`room.${code}`, {
              id: meta.clientId,
              name: meta.name,
              faction,
              status: 'staging',
              roomCode: code,
              joinedAt: Date.now(),
            });
            hub.updatePresence('lobby', meta.clientId, { name: meta.name, faction, status: 'staging', roomCode: code });
            send(ws, roomInfoPayload(room));
            broadcastLobbySnapshot();
            if (msg.autoStart) startRoomMatch(room);
            break;
          }

          case 'join_room': {
            const code = String(msg.code || '').trim().toUpperCase();
            const room = rooms.get(code);
            if (!room) {
              send(ws, { type: 'error', message: `Room ${code || '?'} not found.` });
              return;
            }
            leaveCurrentRoom(meta, ws);
            meta.name = sanitizeName(msg.playerName, meta.name);
            const maxPlayers = room.mode === 'solo' ? 1 : room.mode === 'pvp1v1' ? 2 : 3;
            const currentPlayers = [...room.members.values()].filter((m) => !m.spectator).length;
            const spectator = room.status !== 'lobby' || currentPlayers >= maxPlayers;
            const taken = new Set([...room.members.values()].map((m) => m.faction));
            const desired = validFaction(msg.faction);
            const picked: Faction = !taken.has(desired)
              ? desired
              : (['USA', 'China', 'GLA'] as Faction[]).find((f) => !taken.has(f)) ?? desired;
            meta.faction = picked;

            room.members.set(meta.clientId, {
              clientId: meta.clientId,
              name: meta.name,
              faction: picked,
              team: room.mode === 'coop2v1' ? 1 : currentPlayers + 1,
              spectator,
              ws,
            });
            meta.roomCode = code;
            hub.subscribe(ws, `presence-room.${code}`);
            hub.joinPresence(`room.${code}`, {
              id: meta.clientId,
              name: meta.name,
              faction: picked,
              status: spectator ? 'spectating' : 'staging',
              roomCode: code,
              joinedAt: Date.now(),
            });
            hub.updatePresence('lobby', meta.clientId, {
              name: meta.name,
              faction: picked,
              status: spectator ? 'spectating' : 'staging',
              roomCode: code,
            });
            room.chat.push({
              from: 'SYSTEM',
              text: `${meta.name} joined${spectator ? ' as spectator' : ''}.`,
              ts: Date.now(),
            });
            broadcastRoom(room, roomInfoPayload(room));
            broadcastLobbySnapshot();
            if (room.sim) {
              send(ws, { type: 'match_started', state: room.sim.getSnapshot() });
            }
            break;
          }

          case 'leave_room':
            leaveCurrentRoom(meta, ws);
            send(ws, {
              type: 'left_room',
              rooms: listPublicRooms(),
              presence: hub.getPresence('lobby'),
              leaderboard: store.getLeaderboard(12),
              recentMatches: store.getRecentMatches(8),
            });
            break;

          case 'set_config': {
            if (!meta.roomCode) return;
            const room = rooms.get(meta.roomCode);
            if (!room || room.status !== 'lobby') return;
            const mem = room.members.get(meta.clientId);
            if (mem && msg.faction) {
              mem.faction = validFaction(msg.faction);
              meta.faction = mem.faction;
              hub.updatePresence('lobby', meta.clientId, { faction: mem.faction });
            }
            if (room.hostId === meta.clientId) {
              if (msg.mapId) room.mapId = validMap(msg.mapId);
              if (msg.difficulty) room.difficulty = validDifficulty(msg.difficulty);
              if (msg.mode) room.mode = validMode(msg.mode);
            }
            broadcastRoom(room, roomInfoPayload(room));
            broadcastLobbySnapshot();
            break;
          }

          case 'start_match': {
            if (!meta.roomCode) return;
            const room = rooms.get(meta.roomCode);
            if (!room || room.hostId !== meta.clientId) return;
            startRoomMatch(room);
            break;
          }

          case 'chat': {
            if (!meta.roomCode) return;
            const room = rooms.get(meta.roomCode);
            if (!room) return;
            const text = String(msg.text || '').trim().slice(0, 140);
            if (!text) return;
            const entry = { from: meta.name, text, ts: Date.now() };
            room.chat.push(entry);
            if (room.chat.length > 40) room.chat.shift();
            // Record room chat in Stacks Realtime Replay Buffer for reconnect catch-up!
            hub.channel(`room.${room.code}`).presence('chat', entry);
            broadcastRoom(room, { type: 'chat', entry });
            break;
          }

          case 'cmd': {
            if (!meta.roomCode || !msg.cmd) return;
            const room = rooms.get(meta.roomCode);
            if (!room || room.status !== 'playing' || !room.sim) return;
            const mem = room.members.get(meta.clientId);
            if (!mem || mem.spectator) return;
            const cmd = msg.cmd as PlayerCommand;
            if (cmd.type === 'power' && cmd.kind === 'FactionStrike') {
              emitBattleFeed(`${meta.name} launched a ${mem.faction} Superweapon Strike in [${room.code}]!`, 'power');
            }
            room.sim.applyCommand(meta.clientId, cmd);
            break;
          }
        }
      },
      close(ws) {
        const meta = ws.data;
        sockets.delete(meta.clientId);
        leaveCurrentRoom(meta, ws);
        hub.leavePresence('lobby', meta.clientId);
        hub.unsubscribeAll(ws);
        hub.clearRateBucket(meta.clientId);
        broadcastLobbySnapshot();
      },
    },
  });

  return {
    server,
    port: server.port,
    hub,
    store,
    stop() {
      clearInterval(loop);
      server.stop(true);
      store.close();
    },
  };
}

if (import.meta.main) {
  const port = Number(process.env.PORT || 4173);
  const { port: boundPort } = startOnlineServer(port);
  console.log(`[Generals Online] Powered by Home Runtime + Stacks Realtime`);
  console.log(`  Marketing Site:    http://127.0.0.1:${boundPort}/`);
  console.log(`  Play Online:       http://127.0.0.1:${boundPort}/play`);
  console.log(`  SSE Live Stream:   http://127.0.0.1:${boundPort}/api/stream/lobby`);
  console.log(`  SQLite Leaderboard:http://127.0.0.1:${boundPort}/api/leaderboard`);
  console.log(`  WebSocket API:     ws://127.0.0.1:${boundPort}/ws`);
}
