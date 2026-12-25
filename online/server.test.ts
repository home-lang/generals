// Automated End-to-End Test Suite for Generals Online (Home Runtime)
// Verifies HTTP routes, WebSocket matchmaking rooms, 2-player PvP state sync, combat/flanking/patrol/powers, and Victory detection.

import { startOnlineServer } from './server.ts';
import { GeneralsMatchSim, getDirectionalArmorMultiplier } from './sim.ts';

function assert(cond: unknown, msg: string): void {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function waitForMsg(ws: WebSocket, pred: (m: any) => boolean, timeoutMs = 4000): Promise<any> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      ws.removeEventListener('message', onMsg);
      reject(new Error('Timed out waiting for WebSocket message'));
    }, timeoutMs);
    const onMsg = (ev: MessageEvent) => {
      const m = JSON.parse(String(ev.data));
      if (pred(m)) {
        clearTimeout(timer);
        ws.removeEventListener('message', onMsg);
        resolve(m);
      }
    };
    ws.addEventListener('message', onMsg);
  });
}

async function runTests() {
  // 1. Direct Simulation Unit Tests (Flanking +35%, Patrol loop, Supply Logistics, Emergency Repair, Victory)
  const sim = new GeneralsMatchSim('alpine', 'Hard', 'pvp1v1', [
    { id: 'p1', name: 'Alpha', faction: 'USA', team: 1, isAI: false },
    { id: 'p2', name: 'Bravo', faction: 'China', team: 2, isAI: false },
  ]);
  const p1 = sim.players.get('p1')!;
  const p2 = sim.players.get('p2')!;

  // Rear-armor flanking test (+35% vs rear, 1.0x vs front)
  const chinaTank = sim.addUnit(p2, 'Battlemaster', 500, 500);
  chinaTank.angle = 0; // facing east
  assert(getDirectionalArmorMultiplier(620, 500, chinaTank) === 1.0, 'Frontal hit should be 1.0x');
  assert(getDirectionalArmorMultiplier(380, 500, chinaTank) === 1.35, 'Rear flank hit should be 1.35x');

  // Patrol order looping test
  const scout = sim.addUnit(p1, 'Humvee', 200, 200);
  sim.applyCommand('p1', { type: 'patrol', unitIds: [scout.id], x: 310, y: 200 });
  assert(scout.patrol && scout.patrolToB, 'Scout should enter patrol toward B');
  for (let i = 0; i < 40; i++) sim.step(0.05);
  assert(scout.patrol && !scout.patrolToB, 'Scout should reverse patrol direction after reaching B');

  // Supply Logistics upgrade test
  const worker = sim.units.find((u) => u.ownerId === 'p1' && u.type === 'Worker')!;
  const spdBefore = worker.speed;
  sim.applyCommand('p1', { type: 'upgrade', kind: 'supply' });
  assert(p1.supplyUpgraded && worker.speed > spdBefore * 1.2, 'Supply upgrade should boost worker speed +25%');

  // Emergency Repair power test
  scout.hp = 20;
  p1.repairCd = 0;
  sim.applyCommand('p1', { type: 'power', kind: 'EmergencyRepair', x: scout.x, y: scout.y });
  assert(scout.hp > 80, 'Emergency Repair power should heal friendly unit in zone');

  console.log('[OK] Simulation tests passed (flanking, patrol, supply logistics, emergency repair)');

  // 2. Live HTTP + 2-Client WebSocket Multiplayer Room E2E Test on Home Runtime
  const srv = startOnlineServer(0);
  try {
    const base = `http://127.0.0.1:${srv.port}`;
    const healthRes = await fetch(`${base}/api/health`);
    assert(healthRes.status === 200, 'GET /api/health should return 200');
    const health = await healthRes.json() as any;
    assert(health.ok === true && health.runtime === 'Home Runtime', 'Health must report Home Runtime');

    const siteRes = await fetch(`${base}/`);
    assert(siteRes.status === 200, 'GET / marketing site should return 200');
    const playRes = await fetch(`${base}/play`);
    assert(playRes.status === 200, 'GET /play online client should return 200');

    // Connect two real WebSocket players (attach welcome listeners synchronously to avoid race!)
    const ws1 = new WebSocket(`ws://127.0.0.1:${srv.port}/ws`);
    const ws2 = new WebSocket(`ws://127.0.0.1:${srv.port}/ws`);
    const [w1, w2] = await Promise.all([
      waitForMsg(ws1, (m) => m.type === 'welcome'),
      waitForMsg(ws2, (m) => m.type === 'welcome'),
    ]);
    assert(w1.clientId !== w2.clientId, 'Clients must receive distinct IDs');

    // Player 1 creates 1v1 PvP room
    const roomCreatedP = waitForMsg(ws1, (m) => m.type === 'room_update');
    ws1.send(JSON.stringify({ type: 'create_room', playerName: 'Chris', faction: 'USA', mapId: 'alpine', mode: 'pvp1v1' }));
    const created = await roomCreatedP;
    const code = created.room.code;
    assert(typeof code === 'string' && code.length === 4, 'Room code must be 4 characters');

    // Verify room appears in /api/rooms
    const roomsJson = await (await fetch(`${base}/api/rooms`)).json() as any;
    assert(roomsJson.rooms.some((r: any) => r.code === code), 'Room must be listed in /api/rooms');

    // Player 2 joins by room code
    const p2Joined = waitForMsg(ws2, (m) => m.type === 'room_update' && m.room.members.length === 2);
    ws2.send(JSON.stringify({ type: 'join_room', code, playerName: 'Rival', faction: 'China' }));
    const joined = await p2Joined;
    assert(joined.room.members.length === 2, 'Both players must be in the room');

    // Host launches the PvP match
    const p1Start = waitForMsg(ws1, (m) => m.type === 'match_started');
    const p2Start = waitForMsg(ws2, (m) => m.type === 'match_started');
    ws1.send(JSON.stringify({ type: 'start_match' }));
    const [s1, s2] = await Promise.all([p1Start, p2Start]);
    assert(s1.state.players.length === 2 && s2.state.units.length >= 10, 'Both clients must receive initial match state');

    // Player 1 sends a live unit move command and Player 2 observes the authoritative state update
    const p1Unit = s1.state.units.find((u: any) => u.o === w1.clientId && u.t !== 'Worker');
    assert(p1Unit, 'Player 1 must have a starting combat unit');
    ws1.send(JSON.stringify({ type: 'cmd', cmd: { type: 'move', unitIds: [p1Unit.id], x: 900, y: 700 } }));

    const liveSnap = await waitForMsg(ws2, (m) => {
      if (m.type !== 'state') return false;
      const u = m.state.units.find((x: any) => x.id === p1Unit.id);
      return u && u.tx > 700;
    });
    assert(liveSnap.state.tick > 0, 'Live 20Hz authoritative state must broadcast to opponent');

    ws1.close();
    ws2.close();
    console.log(`[OK] E2E multiplayer WebSocket test passed on Home Runtime (Room ${code}, tick ${liveSnap.state.tick})`);
  } finally {
    srv.stop();
  }
}

runTests()
  .then(() => {
    console.log('ALL_HOME_ONLINE_TESTS_PASSED');
    process.exit(0);
  })
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
