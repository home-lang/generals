// C&C Generals: Zero Hour — Online Multiplayer Server powered by Home Runtime
// Supports live PvP (1v1, 1v1v1 FFA), Co-op vs AI, Solo Skirmish, Lobby Browser, Room Codes, and 20Hz WebSocket state sync.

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

interface ClientMeta {
  clientId: string;
  name: string;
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

export function startOnlineServer(port = Number(process.env.PORT || 4173)) {
  const startedAt = Date.now();
  const rooms = new Map<string, GameRoom>();
  const sockets = new Map<string, any>();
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

  const leaveCurrentRoom = (meta: ClientMeta) => {
    if (!meta.roomCode) return;
    const room = rooms.get(meta.roomCode);
    meta.roomCode = null;
    if (!room) return;
    room.members.delete(meta.clientId);
    if (room.members.size === 0) {
      rooms.delete(room.code);
      return;
    }
    if (room.hostId === meta.clientId) {
      const nextHost = [...room.members.values()][0];
      if (nextHost) room.hostId = nextHost.clientId;
    }
    broadcastRoom(room, roomInfoPayload(room));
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
    broadcastRoom(room, roomInfoPayload(room));
    broadcastRoom(room, { type: 'match_started', state: room.sim.getSnapshot() });
  };

  // Authoritative 20Hz simulation loop across all active rooms
  const TICK_MS = 50;
  const loop = setInterval(() => {
    for (const room of rooms.values()) {
      if (room.status !== 'playing' || !room.sim) continue;
      room.sim.step(TICK_MS / 1000);
      const snap = room.sim.getSnapshot();
      broadcastRoom(room, { type: 'state', state: snap });
      if (snap.winnerTeam !== null) {
        room.status = 'ended';
        broadcastRoom(room, roomInfoPayload(room));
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
          data: { clientId, name: `Commander ${clientSeq - 1}`, roomCode: null },
        });
        if (ok) return;
        return new Response('WebSocket upgrade failed', { status: 400 });
      }

      if (pathname === '/api/health') {
        return Response.json({
          ok: true,
          game: 'Generals Zero Hour Online',
          runtime: 'Home Runtime',
          rooms: rooms.size,
          onlinePlayers: sockets.size,
          uptimeSec: Math.floor((Date.now() - startedAt) / 1000),
        });
      }

      if (pathname === '/api/rooms') {
        return Response.json({ rooms: listPublicRooms() });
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
        sockets.set(ws.data.clientId, ws);
        send(ws, {
          type: 'welcome',
          clientId: ws.data.clientId,
          runtime: 'Home Runtime',
          rooms: listPublicRooms(),
        });
      },
      message(ws, raw) {
        let msg: any;
        try {
          msg = JSON.parse(String(raw));
        } catch {
          return;
        }
        const meta = ws.data;

        switch (msg.type) {
          case 'ping':
            send(ws, { type: 'pong', t: msg.t });
            break;

          case 'list_rooms':
            send(ws, { type: 'rooms', rooms: listPublicRooms() });
            break;

          case 'create_room': {
            leaveCurrentRoom(meta);
            meta.name = sanitizeName(msg.playerName, meta.name);
            const code = makeRoomCode(rooms);
            const mode = validMode(msg.mode);
            const faction = validFaction(msg.faction);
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
              chat: [{ from: 'SYSTEM', text: `Room ${code} created on Home Runtime.`, ts: Date.now() }],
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
            send(ws, roomInfoPayload(room));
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
            leaveCurrentRoom(meta);
            meta.name = sanitizeName(msg.playerName, meta.name);
            const maxPlayers = room.mode === 'solo' ? 1 : room.mode === 'pvp1v1' ? 2 : 3;
            const currentPlayers = [...room.members.values()].filter((m) => !m.spectator).length;
            const spectator = room.status !== 'lobby' || currentPlayers >= maxPlayers;
            const taken = new Set([...room.members.values()].map((m) => m.faction));
            const desired = validFaction(msg.faction);
            const picked: Faction = !taken.has(desired)
              ? desired
              : (['USA', 'China', 'GLA'] as Faction[]).find((f) => !taken.has(f)) ?? desired;

            room.members.set(meta.clientId, {
              clientId: meta.clientId,
              name: meta.name,
              faction: picked,
              team: room.mode === 'coop2v1' ? 1 : currentPlayers + 1,
              spectator,
              ws,
            });
            meta.roomCode = code;
            room.chat.push({
              from: 'SYSTEM',
              text: `${meta.name} joined${spectator ? ' as spectator' : ''}.`,
              ts: Date.now(),
            });
            broadcastRoom(room, roomInfoPayload(room));
            if (room.sim) {
              send(ws, { type: 'match_started', state: room.sim.getSnapshot() });
            }
            break;
          }

          case 'leave_room':
            leaveCurrentRoom(meta);
            send(ws, { type: 'left_room', rooms: listPublicRooms() });
            break;

          case 'set_config': {
            if (!meta.roomCode) return;
            const room = rooms.get(meta.roomCode);
            if (!room || room.status !== 'lobby') return;
            const mem = room.members.get(meta.clientId);
            if (mem && msg.faction) mem.faction = validFaction(msg.faction);
            if (room.hostId === meta.clientId) {
              if (msg.mapId) room.mapId = validMap(msg.mapId);
              if (msg.difficulty) room.difficulty = validDifficulty(msg.difficulty);
              if (msg.mode) room.mode = validMode(msg.mode);
            }
            broadcastRoom(room, roomInfoPayload(room));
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
            broadcastRoom(room, { type: 'chat', entry });
            break;
          }

          case 'cmd': {
            if (!meta.roomCode || !msg.cmd) return;
            const room = rooms.get(meta.roomCode);
            if (!room || room.status !== 'playing' || !room.sim) return;
            const mem = room.members.get(meta.clientId);
            if (!mem || mem.spectator) return;
            room.sim.applyCommand(meta.clientId, msg.cmd as PlayerCommand);
            break;
          }
        }
      },
      close(ws) {
        sockets.delete(ws.data.clientId);
        leaveCurrentRoom(ws.data);
      },
    },
  });

  return {
    server,
    port: server.port,
    stop() {
      clearInterval(loop);
      server.stop(true);
    },
  };
}

if (import.meta.main) {
  const port = Number(process.env.PORT || 4173);
  const { port: boundPort } = startOnlineServer(port);
  console.log(`[Generals Online] Powered by Home Runtime`);
  console.log(`  Marketing Site: http://127.0.0.1:${boundPort}/`);
  console.log(`  Play Online:    http://127.0.0.1:${boundPort}/play`);
  console.log(`  WebSocket API:  ws://127.0.0.1:${boundPort}/ws`);
}
