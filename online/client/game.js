// C&C Generals: Zero Hour — 60 FPS Online Web RTS Client (Home Runtime WebSocket)
(() => {
  const WORLD_W = 2000;
  const WORLD_H = 1400;
  const FACTION_COLORS = {
    USA: '#2b78e4',
    China: '#d9382e',
    GLA: '#d99a26',
  };

  const MAP_OBSTACLES = {
    desert: [
      { x: 610, y: 390, w: 84, h: 58, kind: 'RockMesa' },
      { x: 1230, y: 850, w: 88, h: 62, kind: 'RockMesa' },
    ],
    rivers: [
      { x: 928, y: 0, w: 64, h: 255, kind: 'DeepWater' },
      { x: 918, y: 325, w: 64, h: 320, kind: 'DeepWater' },
      { x: 918, y: 725, w: 64, h: 310, kind: 'DeepWater' },
      { x: 948, y: 1105, w: 64, h: 295, kind: 'DeepWater' },
    ],
    urban: [
      { x: 640, y: 370, w: 130, h: 95, kind: 'CityBlock' },
      { x: 1190, y: 370, w: 130, h: 95, kind: 'CityBlock' },
      { x: 640, y: 885, w: 130, h: 95, kind: 'CityBlock' },
      { x: 1190, y: 885, w: 130, h: 95, kind: 'CityBlock' },
    ],
    alpine: [
      { x: 620, y: 340, w: 175, h: 86, kind: 'AlpineRidge' },
      { x: 1060, y: 330, w: 175, h: 86, kind: 'AlpineRidge' },
      { x: 610, y: 835, w: 185, h: 86, kind: 'AlpineRidge' },
      { x: 1060, y: 845, w: 185, h: 86, kind: 'AlpineRidge' },
    ],
  };

  const WAR_FACTORY_ROSTER = {
    USA: ['Humvee', 'Crusader', 'Paladin', 'Comanche'],
    China: ['Battlemaster', 'QuadCannon', 'Overlord', 'Worker'],
    GLA: ['Technical', 'Scorpion', 'QuadCannon', 'Worker'],
  };

  const UNIT_COSTS = {
    Infantry: 200, Worker: 400, Humvee: 550, Crusader: 800, Paladin: 1100, Comanche: 1200,
    Battlemaster: 800, Overlord: 1800, Technical: 450, Scorpion: 600, QuadCannon: 700,
  };
  const BLD_COSTS = {
    PowerPlant: 500, Barracks: 600, WarFactory: 1000, SupplyCenter: 800, DefenseTurret: 700,
  };
  const BLD_SIZES = {
    PowerPlant: [64, 60], Barracks: [72, 64], WarFactory: [92, 74], SupplyCenter: [82, 64], DefenseTurret: [48, 48],
  };
  const SHORT_UNIT = {
    Infantry: 'INF', Worker: 'DZR', Humvee: 'HUM', Crusader: 'CRU', Paladin: 'PAL', Comanche: 'COM',
    Battlemaster: 'BTM', Overlord: 'OVL', Technical: 'TEC', Scorpion: 'SCP', QuadCannon: 'QAD',
  };

  // Procedural Web Audio SFX (zero external dependencies)
  let audioCtx = null;
  let sfxEnabled = true;
  function playTone(freq, dur, type = 'triangle', gainVal = 0.08, pan = 0) {
    if (!sfxEnabled) return;
    try {
      if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
      if (audioCtx.state === 'suspended') audioCtx.resume();
      const osc = audioCtx.createOscillator();
      const gain = audioCtx.createGain();
      const panner = audioCtx.createStereoPanner ? audioCtx.createStereoPanner() : null;
      osc.type = type;
      osc.frequency.setValueAtTime(freq, audioCtx.currentTime);
      osc.frequency.exponentialRampToValueAtTime(Math.max(40, freq * 0.45), audioCtx.currentTime + dur);
      gain.gain.setValueAtTime(gainVal, audioCtx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, audioCtx.currentTime + dur);
      osc.connect(gain);
      if (panner) {
        panner.pan.value = Math.max(-0.85, Math.min(0.85, pan));
        gain.connect(panner);
        panner.connect(audioCtx.destination);
      } else {
        gain.connect(audioCtx.destination);
      }
      osc.start();
      osc.stop(audioCtx.currentTime + dur);
    } catch (_) {}
  }

  // Client state
  let ws = null;
  let clientId = null;
  let currentRoom = null;
  let snap = null;
  let fogEnabled = true;
  let camX = 0;
  let camY = 0;
  let selectedUnitIds = new Set();
  let selectedBldId = null;
  let controlGroups = Array.from({ length: 10 }, () => []);
  let modeCursor = null; // null | 'attack' | 'patrol' | 'SpySatellite' | 'EmergencyRepair' | 'FactionStrike'
  let placingBld = null; // null | BuildingType
  let dragBox = null;
  let mouseX = 0;
  let mouseY = 0;
  let keys = {};
  let frameCount = 0;
  let evaTimer = 0;
  let lastRenderTime = performance.now();
  let localEffects = []; // { kind, x, y, x2, y2, r, text, color, life, maxLife }
  let craters = []; // { x, y, r, age }
  let treads = []; // { x, y, a, hw, age }
  let teamPings = []; // { x, y, from, label, life, maxLife }
  let lastFeedSeq = 0;
  let feedItems = [];
  let pingIntervalId = null;

  // Lobby config state
  const cfg = { faction: 'USA', mapId: 'desert', mode: 'solo', difficulty: 'Normal' };

  // DOM helpers
  const $ = (id) => document.getElementById(id);
  const canvas = $('game-canvas');
  const ctx = canvas.getContext('2d');
  const mmCanvas = $('minimap-canvas');
  const mmCtx = mmCanvas.getContext('2d');

  function showEva(msg) {
    const el = $('eva-banner');
    el.textContent = msg;
    el.hidden = false;
    evaTimer = 2.6;
  }

  function wireSeg(containerId, key) {
    const el = $(containerId);
    el.querySelectorAll('.seg-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        cfg[key] = btn.dataset.val;
        el.querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('is-active', b === btn));
        if (currentRoom && currentRoom.status === 'lobby') {
          sendWs({ type: 'set_config', [key]: cfg[key] });
        }
      });
    });
  }
  wireSeg('faction-picker', 'faction');
  wireSeg('map-picker', 'mapId');
  wireSeg('mode-picker', 'mode');
  wireSeg('diff-picker', 'difficulty');

  // Stacks Realtime Hub tabs (Rooms / Online Presence / ELO Leaderboard / Live Feed)
  document.querySelectorAll('.hub-tab').forEach((tab) => {
    tab.addEventListener('click', () => {
      const target = tab.dataset.tab;
      document.querySelectorAll('.hub-tab').forEach((t) => t.classList.toggle('is-active', t === tab));
      ['rooms', 'presence', 'leaderboard', 'feed'].forEach((k) => {
        const pane = $(`pane-${k}`);
        if (pane) pane.hidden = k !== target;
      });
    });
  });

  $('player-name').addEventListener('change', () => {
    sendWs({ type: 'identify', playerName: $('player-name').value, faction: cfg.faction });
  });

  function sendWs(payload) {
    if (ws && ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify(payload));
    }
  }

  function sendCmd(cmd) {
    sendWs({ type: 'cmd', cmd });
  }

  function connect() {
    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    ws = new WebSocket(`${proto}//${location.host}/ws`);
    ws.onopen = () => {
      $('conn-pill').textContent = 'Connected: Home + Stacks';
      $('conn-pill').classList.add('is-online');
      sendWs({ type: 'identify', playerName: $('player-name').value, faction: cfg.faction });
      if (lastFeedSeq > 0) {
        sendWs({ type: 'resume', channel: 'battle-feed', since: lastFeedSeq });
      }
      if (!pingIntervalId) {
        pingIntervalId = setInterval(() => sendWs({ type: 'ping', t: performance.now() }), 2500);
      }
    };
    ws.onclose = () => {
      $('conn-pill').textContent = 'Reconnecting...';
      $('conn-pill').classList.remove('is-online');
      setTimeout(connect, 1800);
    };
    ws.onmessage = (e) => {
      const msg = JSON.parse(e.data);
      handleMessage(msg);
    };
  }

  function renderPresenceList(members) {
    const list = $('presence-list');
    const pill = $('presence-pill');
    const count = members ? members.length : 0;
    if (pill) pill.textContent = `Online: ${count}`;
    if (!list) return;
    if (!members || members.length === 0) {
      list.innerHTML = '<p class="empty-msg">No commanders online.</p>';
      return;
    }
    list.innerHTML = members
      .map(
        (m) =>
          `<div class="room-card"><div><strong><span class="status-dot"></span>${m.name}</strong><span class="mono">${m.status.toUpperCase()}${m.roomCode ? ` [${m.roomCode}]` : ''}</span></div><strong class="mono" style="color:${FACTION_COLORS[m.faction] || '#fff'}">${m.faction}</strong></div>`
      )
      .join('');
  }

  function renderLeaderboard(board, matches) {
    const list = $('leaderboard-list');
    if (!list) return;
    const rows = [];
    if (board && board.length > 0) {
      board.forEach((c, i) => {
        rows.push(
          `<div class="room-card"><div><strong>#${i + 1} ${c.name}</strong><span class="mono">${c.wins}W-${c.losses}L | KILLS:${c.kills} | FLANKS:${c.flanks}</span></div><span class="mono elo-badge">${c.elo} ELO</span></div>`
        );
      });
    } else {
      rows.push('<p class="empty-msg">No ranked matches recorded yet. Finish a skirmish or PvP battle to claim #1 ELO!</p>');
    }
    if (matches && matches.length > 0) {
      rows.push('<p class="hub-caption mono" style="margin-top:8px">RECENT BATTLES</p>');
      matches.slice(0, 5).forEach((m) => {
        rows.push(
          `<div class="room-card"><div><strong>${m.winnerName} won ${m.mapId.toUpperCase()}</strong><span class="mono">${m.mode.toUpperCase()} | ${m.durationSec}s | ROOM ${m.roomCode}</span></div></div>`
        );
      });
    }
    list.innerHTML = rows.join('');
  }

  function renderFeedList() {
    const list = $('feed-list');
    if (!list) return;
    if (feedItems.length === 0) {
      list.innerHTML = '<p class="empty-msg">Live battle events, superweapons, and victories stream here.</p>';
      return;
    }
    list.innerHTML = feedItems
      .slice(-12)
      .reverse()
      .map((f) => `<div class="room-card"><div><strong>${f.text}</strong><span class="mono">${(f.kind || 'match').toUpperCase()}</span></div></div>`)
      .join('');
  }

  function renderRoomsList(rooms) {
    const list = $('rooms-list');
    if (!rooms || rooms.length === 0) {
      list.innerHTML = '<p class="empty-msg">No active rooms yet. Host a room or hit Quick Play to launch immediately.</p>';
      return;
    }
    list.innerHTML = '';
    for (const r of rooms) {
      const card = document.createElement('div');
      card.className = 'room-card';
      card.innerHTML = `<div><strong>${r.name} <span class="mono" style="color:var(--accent)">[${r.code}]</span></strong><span>${r.mapId.toUpperCase()} | ${r.mode.toUpperCase()} | ${r.players}/${r.maxPlayers} players | ${r.status}</span></div>`;
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'btn-mini';
      btn.textContent = r.status === 'lobby' ? 'Join' : 'Spectate';
      btn.addEventListener('click', () => {
        sendWs({ type: 'join_room', code: r.code, playerName: $('player-name').value, faction: cfg.faction });
      });
      card.appendChild(btn);
      list.appendChild(card);
    }
  }

  function renderStaging(room) {
    $('browser-view').hidden = true;
    $('room-staging').hidden = false;
    $('staging-title').textContent = `${room.name} (${room.mapId.toUpperCase()} / ${room.mode.toUpperCase()})`;
    $('staging-code').textContent = room.code;
    const memEl = $('staging-members');
    memEl.innerHTML = '';
    for (const m of room.members) {
      const row = document.createElement('div');
      row.className = 'member-row';
      row.innerHTML = `<span>${m.name}${m.id === room.hostId ? ' (HOST)' : ''}${m.spectator ? ' [SPEC]' : ''}</span><strong class="mono" style="color:${FACTION_COLORS[m.faction] || '#fff'}">${m.faction}</strong>`;
      memEl.appendChild(row);
    }
    $('btn-start-match').hidden = room.hostId !== clientId;
    const chatEl = $('staging-chat-log');
    chatEl.innerHTML = room.chat.map((c) => `<div><strong style="color:var(--accent)">${c.from}:</strong> ${c.text}</div>`).join('');
    chatEl.scrollTop = chatEl.scrollHeight;
  }

  function appendChatLine(entry) {
    const line = `<div><strong style="color:var(--accent)">${entry.from}:</strong> ${entry.text}</div>`;
    const sLog = $('staging-chat-log');
    if (sLog) { sLog.insertAdjacentHTML('beforeend', line); sLog.scrollTop = sLog.scrollHeight; }
    const mLog = $('match-chat-log');
    if (mLog) {
      mLog.insertAdjacentHTML('beforeend', line);
      while (mLog.children.length > 6) mLog.removeChild(mLog.firstChild);
    }
  }

  function getMe() {
    if (!snap || !clientId) return null;
    return snap.players.find((p) => p.id === clientId) || null;
  }

  function centerOnHQ() {
    if (!snap) return;
    const b = snap.buildings.find((x) => x.o === clientId && x.t === 'CommandCenter') || snap.buildings.find((x) => x.o === clientId);
    if (b) {
      camX = Math.max(0, Math.min(WORLD_W - canvas.width, b.x + b.w * 0.5 - canvas.width * 0.5));
      camY = Math.max(0, Math.min(WORLD_H - canvas.height, b.y + b.h * 0.5 - canvas.height * 0.5));
    }
  }

  function handleMessage(msg) {
    if (msg.type === 'welcome') {
      clientId = msg.clientId;
      renderRoomsList(msg.rooms);
      renderPresenceList(msg.presence);
      renderLeaderboard(msg.leaderboard, msg.recentMatches);
      if (Array.isArray(msg.feed)) {
        feedItems = msg.feed.slice(-15);
        renderFeedList();
      }
    } else if (msg.type === 'pong') {
      const ms = Math.max(1, Math.round(performance.now() - msg.t));
      $('ping-pill').textContent = `${ms} ms`;
      $('hud-ping').textContent = `${ms}ms`;
    } else if (msg.type === 'rooms') {
      renderRoomsList(msg.rooms);
      if (msg.presence) renderPresenceList(msg.presence);
      if (msg.leaderboard) renderLeaderboard(msg.leaderboard, msg.recentMatches);
    } else if (msg.type === 'channel_event') {
      if (msg.channel === 'battle-feed' && msg.seq) lastFeedSeq = Math.max(lastFeedSeq, msg.seq);
      if (msg.channel === 'presence-lobby') {
        if (msg.event === 'rooms_updated' && msg.data) {
          renderRoomsList(msg.data.rooms);
          renderPresenceList(msg.data.presence);
        } else if (msg.event.startsWith('presence:') && msg.data?.members) {
          renderPresenceList(msg.data.members);
        } else if (msg.event === 'leaderboard_updated' && msg.data) {
          renderLeaderboard(msg.data.leaderboard, msg.data.recentMatches);
        }
      } else if (msg.channel === 'battle-feed' && msg.event === 'feed_entry' && msg.data) {
        feedItems.push(msg.data);
        if (feedItems.length > 24) feedItems.shift();
        renderFeedList();
      }
    } else if (msg.type === 'replay' && Array.isArray(msg.messages)) {
      for (const m of msg.messages) {
        if (m.seq) lastFeedSeq = Math.max(lastFeedSeq, m.seq);
        if (m.channel === 'battle-feed' && m.data) feedItems.push(m.data);
      }
      renderFeedList();
    } else if (msg.type === 'whisper' && msg.event === 'client-ping' && msg.data) {
      teamPings.push({ x: msg.data.x, y: msg.data.y, from: msg.data.from, label: msg.data.label || 'PING', life: 4.0, maxLife: 4.0 });
      showEva(`TACTICAL PING FROM ${msg.data.from.toUpperCase()}`);
      playTone(860, 0.14, 'sine', 0.08);
    } else if (msg.type === 'room_update') {
      currentRoom = msg.room;
      if (currentRoom.status === 'lobby') {
        renderStaging(currentRoom);
      }
      $('hud-room-badge').textContent = `ROOM ${currentRoom.code}`;
    } else if (msg.type === 'left_room') {
      currentRoom = null;
      snap = null;
      $('room-staging').hidden = true;
      $('browser-view').hidden = false;
      $('game-screen').hidden = true;
      $('lobby-screen').hidden = false;
      $('debrief-modal').hidden = true;
      renderRoomsList(msg.rooms);
      if (msg.presence) renderPresenceList(msg.presence);
      if (msg.leaderboard) renderLeaderboard(msg.leaderboard, msg.recentMatches);
    } else if (msg.type === 'chat') {
      appendChatLine(msg.entry);
    } else if (msg.type === 'error') {
      showEva(msg.message);
      alert(msg.message);
    } else if (msg.type === 'match_started') {
      snap = msg.state;
      craters = [];
      treads = [];
      localEffects = [];
      selectedUnitIds.clear();
      selectedBldId = null;
      modeCursor = null;
      placingBld = null;
      $('lobby-screen').hidden = true;
      $('game-screen').hidden = false;
      $('debrief-modal').hidden = true;
      resizeCanvas();
      centerOnHQ();
      showEva('BATTLEFIELD LIVE - DESTROY ENEMY COMMAND CENTERS!');
      playTone(520, 0.16, 'triangle', 0.1);
      refreshHudUI();
    } else if (msg.type === 'state') {
      snap = msg.state;
      ingestEvents(snap.events || []);
      // Prune dead selections
      const aliveU = new Set(snap.units.map((u) => u.id));
      for (const id of [...selectedUnitIds]) {
        if (!aliveU.has(id)) selectedUnitIds.delete(id);
      }
      if (selectedBldId && !snap.buildings.some((b) => b.id === selectedBldId)) {
        selectedBldId = null;
      }
      refreshHudUI();
      if (snap.winnerTeam !== null && $('debrief-modal').hidden) {
        showDebrief();
      }
    }
  }

  function ingestEvents(events) {
    for (const ev of events) {
      const pan = Math.max(-0.85, Math.min(0.85, ((ev.x - camX) / Math.max(1, canvas.width)) * 2 - 1));
      if (ev.kind === 'Explosion') {
        localEffects.push({ kind: 'Explosion', x: ev.x, y: ev.y, r: ev.r || 24, life: 0.45, maxLife: 0.45 });
        craters.push({ x: ev.x, y: ev.y, r: (ev.r || 24) * 0.45, age: 0 });
        if (craters.length > 48) craters.shift();
        playTone(130, 0.22, 'sawtooth', 0.06, pan);
      } else if (ev.kind === 'Laser') {
        localEffects.push({ kind: 'Laser', x: ev.x, y: ev.y, x2: ev.x2, y2: ev.y2, life: 0.24, maxLife: 0.24 });
        playTone(880, 0.1, 'sine', 0.05, pan);
      } else if (ev.kind === 'Popup') {
        localEffects.push({ kind: 'Popup', x: ev.x, y: ev.y, text: ev.text, color: ev.color || '#f6c945', life: 1.3, maxLife: 1.3 });
      } else if (ev.kind === 'Flank') {
        playTone(620, 0.11, 'square', 0.05, pan);
      }
    }
  }

  function showDebrief() {
    const me = getMe();
    const won = me && snap.winnerTeam === me.team;
    $('debrief-title').textContent = me ? (won ? 'VICTORY!' : 'DEFEAT') : `WINNER: ${snap.winnerName}`;
    $('debrief-sub').textContent = `Winner: ${snap.winnerName} | ${snap.mapId.toUpperCase()} | ${formatTime(snap.time)}`;
    if (me) {
      const kd = (me.kills / Math.max(1, me.losses)).toFixed(1);
      const grade = !won ? (Number(kd) >= 1.5 ? 'B' : 'C') : (Number(kd) >= 3 && snap.time <= 360 ? 'S+' : Number(kd) >= 2 ? 'S' : 'A');
      $('debrief-stats').innerHTML =
        `TACTICAL GRADE: <strong>${grade}</strong><br>` +
        `K/D: ${me.kills}/${me.losses} (${kd}) | FLANKS: ${me.flanks}<br>` +
        `RANK ${me.rank} (${me.xp} XP) | RAZED: ${me.razed} | EARNED: $${me.earned}`;
    } else {
      $('debrief-stats').textContent = `Match completed in ${formatTime(snap.time)}.`;
    }
    $('debrief-modal').hidden = false;
  }

  function formatTime(sec) {
    const m = Math.floor(sec / 60);
    const s = Math.floor(sec % 60);
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  }

  // Lobby button wiring
  $('btn-quick-play').addEventListener('click', () => {
    sendWs({
      type: 'create_room',
      playerName: $('player-name').value,
      faction: cfg.faction,
      mapId: cfg.mapId,
      difficulty: cfg.difficulty,
      mode: cfg.mode,
      autoStart: true,
    });
  });

  $('btn-create-room').addEventListener('click', () => {
    sendWs({
      type: 'create_room',
      playerName: $('player-name').value,
      faction: cfg.faction,
      mapId: cfg.mapId,
      difficulty: cfg.difficulty,
      mode: cfg.mode === 'solo' ? 'pvp1v1' : cfg.mode,
      autoStart: false,
    });
  });

  $('btn-refresh').addEventListener('click', () => sendWs({ type: 'list_rooms' }));
  $('btn-join-code').addEventListener('click', () => {
    const code = $('join-code-input').value.trim().toUpperCase();
    if (code) sendWs({ type: 'join_room', code, playerName: $('player-name').value, faction: cfg.faction });
  });
  $('btn-leave-room').addEventListener('click', () => sendWs({ type: 'leave_room' }));
  $('btn-start-match').addEventListener('click', () => sendWs({ type: 'start_match' }));
  $('hud-exit-btn').addEventListener('click', () => sendWs({ type: 'leave_room' }));
  $('btn-debrief-lobby').addEventListener('click', () => sendWs({ type: 'leave_room' }));

  $('staging-chat-form').addEventListener('submit', (e) => {
    e.preventDefault();
    const inp = $('staging-chat-input');
    if (inp.value.trim()) {
      sendWs({ type: 'chat', text: inp.value.trim() });
      inp.value = '';
    }
  });

  $('match-chat-form').addEventListener('submit', (e) => {
    e.preventDefault();
    const inp = $('match-chat-input');
    if (inp.value.trim()) sendWs({ type: 'chat', text: inp.value.trim() });
    inp.value = '';
    $('match-chat-form').hidden = true;
  });

  // Top HUD buttons
  $('hud-ping-mode-btn').addEventListener('click', () => {
    placingBld = null;
    modeCursor = 'ping';
    showEva('TACTICAL PING: CLICK MAP OR MINIMAP TO ALERT TEAM');
  });
  $('hud-gg-btn').addEventListener('click', () => {
    if (!snap || snap.winnerTeam !== null) return;
    sendCmd({ type: 'surrender' });
  });
  $('hud-fog-btn').addEventListener('click', () => {
    fogEnabled = !fogEnabled;
    $('hud-fog-btn').textContent = fogEnabled ? 'FOG: ON' : 'FOG: OFF';
  });
  $('hud-sfx-btn').addEventListener('click', () => {
    sfxEnabled = !sfxEnabled;
    $('hud-sfx-btn').textContent = sfxEnabled ? 'SFX: ON' : 'SFX: OFF';
  });
  $('hud-army-btn').addEventListener('click', () => {
    if (!snap) return;
    selectedBldId = null;
    selectedUnitIds = new Set(snap.units.filter((u) => u.o === clientId && u.t !== 'Worker').map((u) => u.id));
    refreshHudUI();
  });
  $('hud-dozer-btn').addEventListener('click', () => {
    if (!snap) return;
    const w = snap.units.find((u) => u.o === clientId && u.t === 'Worker');
    if (w) {
      selectedBldId = null;
      selectedUnitIds = new Set([w.id]);
      camX = Math.max(0, Math.min(WORLD_W - canvas.width, w.x - canvas.width * 0.5));
      camY = Math.max(0, Math.min(WORLD_H - canvas.height, w.y - canvas.height * 0.5));
      refreshHudUI();
    }
  });

  // Generals Power buttons
  const bindPowerBtn = (id, kind, msg) => {
    $(id).addEventListener('click', () => {
      placingBld = null;
      modeCursor = kind;
      showEva(msg);
    });
  };
  bindPowerBtn('pwr-spy', 'SpySatellite', 'SPY SATELLITE: CLICK TARGET');
  bindPowerBtn('pwr-rep', 'EmergencyRepair', 'EMERGENCY REPAIR: CLICK TARGET ZONE');
  bindPowerBtn('pwr-stk', 'FactionStrike', 'GENERAL STRIKE: CLICK TARGET');

  // Dynamic HUD Cards & Inspector Refresh
  let lastCardKey = '';
  function refreshHudUI() {
    if (!snap) return;
    const me = getMe();
    $('hud-timer').textContent = formatTime(snap.time);
    if (me) {
      $('hud-faction').textContent = me.faction;
      $('hud-faction').style.background = FACTION_COLORS[me.faction] || '#2b78e4';
      $('hud-money').textContent = `$${me.money}`;
      const pwrEl = $('hud-power');
      pwrEl.textContent = me.faction === 'GLA' ? 'PWR N/A' : `PWR ${me.powerNet >= 0 ? '+' : ''}${me.powerNet}`;
      pwrEl.classList.toggle('is-low', me.faction !== 'GLA' && me.powerNet < 0);
      $('hud-rank').textContent = `RANK ${me.rank} (${me.xp}XP)`;

      const myUnits = snap.units.filter((u) => u.o === clientId);
      $('hud-army-btn').textContent = `ARMY: ${myUnits.filter((u) => u.t !== 'Worker').length}`;
      $('hud-dozer-btn').textContent = `DOZER: ${myUnits.filter((u) => u.t === 'Worker').length}`;

      $('pwr-spy-cd').textContent = me.spyCd <= 0 ? 'READY' : `${Math.ceil(me.spyCd)}S`;
      $('pwr-spy').classList.toggle('is-ready', me.spyCd <= 0);
      $('pwr-rep-cd').textContent = me.repairCd <= 0 ? 'READY' : `${Math.ceil(me.repairCd)}S`;
      $('pwr-rep').classList.toggle('is-ready', me.repairCd <= 0);
      $('pwr-stk-name').textContent = me.faction === 'USA' ? 'PARTICLE' : me.faction === 'China' ? 'NUKE' : 'SCUD';
      $('pwr-stk-cd').textContent = me.strikeCd <= 0 ? 'READY!' : `${Math.ceil(me.strikeCd)}S`;
      $('pwr-stk').classList.toggle('is-ready', me.strikeCd <= 0);
    }

    // Build / Production Cards
    const selBld = selectedBldId ? snap.buildings.find((b) => b.id === selectedBldId && b.o === clientId) : null;
    const cardKey = selBld
      ? `${selBld.id}:${selBld.t}:${me?.armorUpgraded}:${me?.weaponUpgraded}:${me?.supplyUpgraded}:${selBld.q.length}`
      : 'none';
    if (cardKey !== lastCardKey) {
      lastCardKey = cardKey;
      const cardsEl = $('hud-cards');
      cardsEl.innerHTML = '';
      if (selBld && me) {
        const keysHot = ['Q', 'E', 'Z', 'C', '', ''];
        const addCard = (key, name, cost, onClick) => {
          const btn = document.createElement('button');
          btn.type = 'button';
          btn.className = 'build-card';
          btn.innerHTML = `<span class="card-key">${key}</span><span class="card-name">${name}</span><span class="card-cost">${cost}</span>`;
          btn.addEventListener('click', onClick);
          cardsEl.appendChild(btn);
        };
        if (selBld.t === 'CommandCenter') {
          const blds = [
            ['PowerPlant', 'POWER'], ['Barracks', 'BKS'], ['WarFactory', 'WARFAC'],
            ['SupplyCenter', 'SUPPLY'], ['DefenseTurret', 'TURRET'],
          ];
          blds.forEach(([bt, lbl], i) => {
            addCard(keysHot[i], lbl, `$${BLD_COSTS[bt]}`, () => {
              modeCursor = null;
              placingBld = bt;
              showEva(`PLACE ${lbl}: LEFT-CLICK MAP (RIGHT-CLICK CANCEL)`);
            });
          });
          addCard('', 'DOZER', '$400', (e) => sendCmd({ type: 'train', bldId: selBld.id, unitType: 'Worker', batch: e.shiftKey }));
        } else if (selBld.t === 'Barracks') {
          addCard('Q', 'INFANTRY', '$200', (e) => sendCmd({ type: 'train', bldId: selBld.id, unitType: 'Infantry', batch: e.shiftKey }));
          addCard('E', 'DOZER', '$400', (e) => sendCmd({ type: 'train', bldId: selBld.id, unitType: 'Worker', batch: e.shiftKey }));
        } else if (selBld.t === 'WarFactory') {
          WAR_FACTORY_ROSTER[me.faction].forEach((ut, i) => {
            addCard(keysHot[i], SHORT_UNIT[ut], `$${UNIT_COSTS[ut]}`, (e) => sendCmd({ type: 'train', bldId: selBld.id, unitType: ut, batch: e.shiftKey }));
          });
          addCard('', 'ARMOR+', me.armorUpgraded ? 'DONE' : '$1000', () => sendCmd({ type: 'upgrade', kind: 'armor' }));
          addCard('', 'WEAP+', me.weaponUpgraded ? 'DONE' : '$1200', () => sendCmd({ type: 'upgrade', kind: 'weapon' }));
        } else if (selBld.t === 'SupplyCenter') {
          const nm = me.faction === 'GLA' ? 'SHOES' : 'SUPPLY+';
          addCard('Q', nm, me.supplyUpgraded ? 'DONE' : '$900', () => sendCmd({ type: 'upgrade', kind: 'supply' }));
        }
      }
    }

    // Inspector Panel
    const titleEl = $('insp-title');
    const chipsEl = $('insp-chips');
    const actsEl = $('insp-actions');
    const selUnits = snap.units.filter((u) => selectedUnitIds.has(u.id));
    chipsEl.innerHTML = '';
    actsEl.innerHTML = '';

    if (selUnits.length > 0) {
      titleEl.textContent = selUnits.length > 1
        ? `${selUnits.length} UNITS [${me ? me.formation.toUpperCase() : 'LINE'}]`
        : `${selUnits[0].t.toUpperCase()} (${selUnits[0].hp}/${selUnits[0].mhp})`;

      if (selUnits.length > 1) {
        const counts = {};
        for (const u of selUnits) counts[u.t] = (counts[u.t] || 0) + 1;
        Object.entries(counts).slice(0, 4).forEach(([ut, cnt]) => {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'chip-btn';
          b.textContent = `${cnt}x${SHORT_UNIT[ut] || ut}`;
          b.title = 'Click: isolate type | Shift+Click: exclude';
          b.addEventListener('click', (e) => {
            const next = selUnits.filter((u) => (e.shiftKey ? u.t !== ut : u.t === ut)).map((u) => u.id);
            if (next.length) selectedUnitIds = new Set(next);
            refreshHudUI();
          });
          chipsEl.appendChild(b);
        });
      }

      const addAct = (lbl, fn) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'act-btn';
        b.textContent = lbl;
        b.addEventListener('click', fn);
        actsEl.appendChild(b);
      };
      addAct('[G]ATK', () => { modeCursor = 'attack'; showEva('ATTACK-MOVE: CLICK TARGET'); });
      addAct('[J]PTL', () => { modeCursor = 'patrol'; showEva('PATROL: CLICK ROUTE END'); });
      addAct('[T]SCT', () => sendCmd({ type: 'scatter', unitIds: [...selectedUnitIds] }));
      addAct('[R]RET', (e) => sendCmd({ type: 'retreat', unitIds: [...selectedUnitIds], woundedOnly: e.shiftKey }));
      addAct('[K]HLD', () => sendCmd({ type: 'hold', unitIds: [...selectedUnitIds] }));
      addAct('[L]FRM', () => sendCmd({ type: 'formation' }));
    } else if (selBld) {
      titleEl.textContent = `${selBld.t.toUpperCase()} (${selBld.hp}/${selBld.mhp})`;
      const repBtn = document.createElement('button');
      repBtn.type = 'button';
      repBtn.className = 'act-btn';
      repBtn.textContent = selBld.rep ? 'REPAIRING...' : '[R] REPAIR';
      repBtn.addEventListener('click', () => sendCmd({ type: 'repair_bld', bldId: selBld.id }));
      const sellBtn = document.createElement('button');
      sellBtn.type = 'button';
      sellBtn.className = 'act-btn';
      sellBtn.textContent = '[DEL] SELL';
      sellBtn.addEventListener('click', () => sendCmd({ type: 'sell_bld', bldId: selBld.id }));
      actsEl.appendChild(repBtn);
      actsEl.appendChild(sellBtn);
    } else {
      titleEl.textContent = 'SELECT UNITS OR BASE [F1-F4]';
    }
  }

  // Canvas Input & Controls
  function resizeCanvas() {
    const wrap = canvas.parentElement;
    if (!wrap) return;
    canvas.width = wrap.clientWidth;
    canvas.height = wrap.clientHeight;
  }
  window.addEventListener('resize', resizeCanvas);

  canvas.addEventListener('contextmenu', (e) => e.preventDefault());
  mmCanvas.addEventListener('contextmenu', (e) => e.preventDefault());

  canvas.addEventListener('mousemove', (e) => {
    const rect = canvas.getBoundingClientRect();
    mouseX = e.clientX - rect.left;
    mouseY = e.clientY - rect.top;
    if (dragBox) {
      dragBox.x2 = mouseX + camX;
      dragBox.y2 = mouseY + camY;
    }
  });

  canvas.addEventListener('mousedown', (e) => {
    if (!snap) return;
    const rect = canvas.getBoundingClientRect();
    const sx = e.clientX - rect.left;
    const sy = e.clientY - rect.top;
    const wx = sx + camX;
    const wy = sy + camY;

    if (e.button === 2) {
      // Right-click cancels placement/modes or issues contextual orders
      if (placingBld) { placingBld = null; showEva('PLACEMENT CANCELLED'); return; }
      if (modeCursor) { modeCursor = null; return; }
      if (selectedUnitIds.size > 0) {
        const me = getMe();
        const enemyU = snap.units.find((u) => me && u.tm !== me.team && Math.hypot(u.x - wx, u.y - wy) <= Math.max(18, u.s * 0.7));
        if (enemyU) {
          sendCmd({ type: 'focus_unit', unitIds: [...selectedUnitIds], targetId: enemyU.id });
          localEffects.push({ kind: 'Ring', x: enemyU.x, y: enemyU.y, color: '#f05248', life: 0.45, maxLife: 0.45 });
          return;
        }
        const enemyB = snap.buildings.find((b) => me && b.tm !== me.team && wx >= b.x && wx <= b.x + b.w && wy >= b.y && wy <= b.y + b.h);
        if (enemyB) {
          sendCmd({ type: 'focus_bld', unitIds: [...selectedUnitIds], targetId: enemyB.id });
          localEffects.push({ kind: 'Ring', x: enemyB.x + enemyB.w * 0.5, y: enemyB.y + enemyB.h * 0.5, color: '#f05248', life: 0.45, maxLife: 0.45 });
          return;
        }
        sendCmd({ type: 'move', unitIds: [...selectedUnitIds], x: wx, y: wy, attackMove: e.shiftKey });
        localEffects.push({ kind: 'Ring', x: wx, y: wy, color: e.shiftKey ? '#f05248' : '#2ee66b', life: 0.45, maxLife: 0.45 });
        playTone(420, 0.06, 'sine', 0.05);
      } else if (selectedBldId) {
        sendCmd({ type: 'rally', bldId: selectedBldId, x: wx, y: wy });
        localEffects.push({ kind: 'Ring', x: wx, y: wy, color: '#38c9f5', life: 0.45, maxLife: 0.45 });
      }
      return;
    }

    if (e.button === 0) {
      if (e.altKey || modeCursor === 'ping') {
        sendWs({ type: 'whisper', event: 'client-ping', x: wx, y: wy, label: 'ATTACK' });
        modeCursor = null;
        return;
      }
      if (placingBld) {
        sendCmd({ type: 'build', bldType: placingBld, x: wx, y: wy });
        if (!e.shiftKey) placingBld = null;
        playTone(300, 0.1, 'triangle', 0.07);
        return;
      }
      if (modeCursor) {
        if (modeCursor === 'attack' && selectedUnitIds.size > 0) {
          sendCmd({ type: 'move', unitIds: [...selectedUnitIds], x: wx, y: wy, attackMove: true });
          localEffects.push({ kind: 'Ring', x: wx, y: wy, color: '#f05248', life: 0.45, maxLife: 0.45 });
        } else if (modeCursor === 'patrol' && selectedUnitIds.size > 0) {
          sendCmd({ type: 'patrol', unitIds: [...selectedUnitIds], x: wx, y: wy });
          localEffects.push({ kind: 'Ring', x: wx, y: wy, color: '#38c9f5', life: 0.45, maxLife: 0.45 });
        } else if (modeCursor === 'SpySatellite' || modeCursor === 'EmergencyRepair' || modeCursor === 'FactionStrike') {
          sendCmd({ type: 'power', kind: modeCursor, x: wx, y: wy });
          playTone(680, 0.2, 'sine', 0.08);
        }
        modeCursor = null;
        return;
      }

      // Click own unit (double-click selects all visible of same type!), own building, or start box drag
      const clickedU = snap.units.find((u) => u.o === clientId && Math.hypot(u.x - wx, u.y - wy) <= Math.max(16, u.s * 0.65));
      if (clickedU) {
        selectedBldId = null;
        if (!e.shiftKey) selectedUnitIds.clear();
        if (e.detail >= 2) {
          for (const o of snap.units) {
            if (o.o === clientId && o.t === clickedU.t && o.x >= camX && o.x <= camX + canvas.width && o.y >= camY && o.y <= camY + canvas.height) {
              selectedUnitIds.add(o.id);
            }
          }
        } else {
          selectedUnitIds.add(clickedU.id);
        }
        refreshHudUI();
        return;
      }
      const clickedB = snap.buildings.find((b) => b.o === clientId && wx >= b.x && wx <= b.x + b.w && wy >= b.y && wy <= b.y + b.h);
      if (clickedB) {
        selectedUnitIds.clear();
        selectedBldId = clickedB.id;
        refreshHudUI();
        return;
      }
      if (!e.shiftKey) {
        selectedUnitIds.clear();
        selectedBldId = null;
      }
      dragBox = { x1: wx, y1: wy, x2: wx, y2: wy };
    }
  });

  window.addEventListener('mouseup', () => {
    if (!dragBox || !snap) return;
    const minX = Math.min(dragBox.x1, dragBox.x2);
    const maxX = Math.max(dragBox.x1, dragBox.x2);
    const minY = Math.min(dragBox.y1, dragBox.y2);
    const maxY = Math.max(dragBox.y1, dragBox.y2);
    dragBox = null;
    if (maxX - minX < 6 && maxY - minY < 6) { refreshHudUI(); return; }
    const inBox = snap.units.filter((u) => u.o === clientId && u.x >= minX && u.x <= maxX && u.y >= minY && u.y <= maxY);
    const combat = inBox.filter((u) => u.t !== 'Worker');
    const pick = combat.length > 0 ? combat : inBox;
    for (const u of pick) selectedUnitIds.add(u.id);
    if (pick.length > 0) selectedBldId = null;
    refreshHudUI();
  });

  // Minimap click / right-click
  mmCanvas.addEventListener('mousedown', (e) => {
    if (!snap) return;
    const rect = mmCanvas.getBoundingClientRect();
    const wx = ((e.clientX - rect.left) / mmCanvas.width) * WORLD_W;
    const wy = ((e.clientY - rect.top) / mmCanvas.height) * WORLD_H;
    if (e.button === 2 && selectedUnitIds.size > 0) {
      sendCmd({ type: 'move', unitIds: [...selectedUnitIds], x: wx, y: wy, attackMove: e.shiftKey });
    } else if (e.button === 0) {
      if (modeCursor === 'SpySatellite' || modeCursor === 'EmergencyRepair' || modeCursor === 'FactionStrike') {
        sendCmd({ type: 'power', kind: modeCursor, x: wx, y: wy });
        modeCursor = null;
        return;
      }
      camX = Math.max(0, Math.min(WORLD_W - canvas.width, wx - canvas.width * 0.5));
      camY = Math.max(0, Math.min(WORLD_H - canvas.height, wy - canvas.height * 0.5));
    }
  });

  // Keyboard shortcuts
  window.addEventListener('keydown', (e) => {
    if ($('game-screen').hidden) return;
    if (document.activeElement && document.activeElement.tagName === 'INPUT') {
      if (e.key === 'Escape') {
        $('match-chat-form').hidden = true;
        document.activeElement.blur();
      }
      return;
    }
    const k = e.key.toLowerCase();
    keys[k] = true;

    if (e.key === 'Enter') {
      e.preventDefault();
      $('match-chat-form').hidden = false;
      $('match-chat-input').focus();
      return;
    }
    if (e.key === 'Escape') {
      placingBld = null;
      modeCursor = null;
      selectedUnitIds.clear();
      selectedBldId = null;
      refreshHudUI();
      return;
    }
    if (k === 'h') centerOnHQ();
    else if (k === 'g' && selectedUnitIds.size > 0) { modeCursor = 'attack'; showEva('ATTACK-MOVE: CLICK TARGET'); }
    else if (k === 'j' && selectedUnitIds.size > 0) { modeCursor = 'patrol'; showEva('PATROL: CLICK ROUTE END'); }
    else if (k === 't' && selectedUnitIds.size > 0) sendCmd({ type: 'scatter', unitIds: [...selectedUnitIds] });
    else if (k === 'k' && selectedUnitIds.size > 0) sendCmd({ type: 'hold', unitIds: [...selectedUnitIds] });
    else if (k === 'x' && selectedUnitIds.size > 0) sendCmd({ type: 'stop', unitIds: [...selectedUnitIds] });
    else if (k === 'l') { sendCmd({ type: 'formation' }); showEva('CYCLED FORMATION'); }
    else if (k === 'r') {
      if (selectedUnitIds.size > 0) sendCmd({ type: 'retreat', unitIds: [...selectedUnitIds], woundedOnly: e.shiftKey });
      else if (selectedBldId) sendCmd({ type: 'repair_bld', bldId: selectedBldId });
    }
    else if ((e.key === 'Delete' || e.key === 'Backspace') && selectedBldId) sendCmd({ type: 'sell_bld', bldId: selectedBldId });
    else if (k === 'v') { modeCursor = 'SpySatellite'; showEva('SPY SATELLITE: CLICK TARGET'); }
    else if (k === 'u') { modeCursor = 'EmergencyRepair'; showEva('EMERGENCY REPAIR: CLICK TARGET'); }
    else if (k === 'b') { modeCursor = 'FactionStrike'; showEva('GENERAL STRIKE: CLICK TARGET'); }
    else if (e.key === 'F1' || e.key === 'F2' || e.key === 'F3' || e.key === 'F4') {
      e.preventDefault();
      const mapT = { F1: 'CommandCenter', F2: 'Barracks', F3: 'WarFactory', F4: 'SupplyCenter' }[e.key];
      const b = snap && snap.buildings.find((x) => x.o === clientId && x.t === mapT);
      if (b) { selectedUnitIds.clear(); selectedBldId = b.id; refreshHudUI(); }
    } else if (k >= '1' && k <= '9') {
      const idx = Number(k);
      if (e.ctrlKey || e.altKey) {
        controlGroups[idx] = [...selectedUnitIds];
        showEva(`GROUP ${idx} ASSIGNED`);
      } else if (controlGroups[idx].length > 0) {
        selectedBldId = null;
        selectedUnitIds = new Set(controlGroups[idx]);
        refreshHudUI();
      }
    } else if (selectedBldId && ['q', 'e', 'z', 'c'].includes(k)) {
      const slot = ['q', 'e', 'z', 'c'].indexOf(k);
      const cards = $('hud-cards').querySelectorAll('.build-card');
      if (cards[slot]) cards[slot].click();
    }
  });
  window.addEventListener('keyup', (e) => { keys[e.key.toLowerCase()] = false; });

  // Fog visibility helper
  function isVisible(wx, wy) {
    if (!fogEnabled || !snap) return true;
    const me = getMe();
    if (!me) return true; // Spectator sees whole map
    for (const u of snap.units) {
      if (u.tm === me.team && Math.hypot(u.x - wx, u.y - wy) <= 230) return true;
    }
    for (const b of snap.buildings) {
      if (b.tm === me.team && Math.hypot(b.x + b.w * 0.5 - wx, b.y + b.h * 0.5 - wy) <= 270) return true;
    }
    for (const ap of snap.powers) {
      if (ap.k === 'SpySatellite' && Math.hypot(ap.x - wx, ap.y - wy) <= ap.r) return true;
    }
    return false;
  }

  // Main 60 FPS Render Loop
  function renderLoop(now) {
    const dt = Math.min(0.05, (now - lastRenderTime) / 1000);
    lastRenderTime = now;
    frameCount++;

    if (evaTimer > 0) {
      evaTimer -= dt;
      if (evaTimer <= 0) $('eva-banner').hidden = true;
    }

    if (!$('game-screen').hidden && snap) {
      // Smooth WASD / Arrow camera pan
      const panSpeed = 520 * dt;
      if (keys['w'] || keys['arrowup']) camY -= panSpeed;
      if (keys['s'] || keys['arrowdown']) camY += panSpeed;
      if (keys['a'] || keys['arrowleft']) camX -= panSpeed;
      if (keys['d'] || keys['arrowright']) camX += panSpeed;
      camX = Math.max(0, Math.min(Math.max(0, WORLD_W - canvas.width), camX));
      camY = Math.max(0, Math.min(Math.max(0, WORLD_H - canvas.height), camY));

      // Drop tank treads periodically
      if (frameCount % 12 === 0) {
        for (const u of snap.units) {
          if (u.air || u.t === 'Infantry') continue;
          if (Math.hypot(u.tx - u.x, u.ty - u.y) > 8) {
            treads.push({ x: u.x, y: u.y, a: u.a, hw: u.s * 0.34, age: 0 });
            if (treads.length > 96) treads.shift();
          }
        }
      }
      for (const tr of treads) tr.age += dt;
      treads = treads.filter((tr) => tr.age < 12);
      for (const c of craters) c.age += dt;
      craters = craters.filter((c) => c.age < 35);
      for (const ef of localEffects) ef.life -= dt;
      localEffects = localEffects.filter((ef) => ef.life > 0);
      for (const tp of teamPings) tp.life -= dt;
      teamPings = teamPings.filter((tp) => tp.life > 0);

      drawBattlefield();
      drawMinimap();
    }

    requestAnimationFrame(renderLoop);
  }

  function drawBattlefield() {
    const w = canvas.width;
    const h = canvas.height;
    const mapId = snap.mapId || 'desert';

    // Biome background
    const bgMap = { desert: '#968055', rivers: '#4f733e', urban: '#60646c', alpine: '#bdccd9' };
    ctx.fillStyle = bgMap[mapId] || '#968055';
    ctx.fillRect(0, 0, w, h);

    ctx.save();
    ctx.translate(-camX, -camY);

    // Subtle tactical grid
    ctx.strokeStyle = mapId === 'alpine' ? 'rgba(20,38,60,0.08)' : 'rgba(0,0,0,0.08)';
    ctx.lineWidth = 1;
    for (let x = 0; x <= WORLD_W; x += 64) { ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, WORLD_H); ctx.stroke(); }
    for (let y = 0; y <= WORLD_H; y += 64) { ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(WORLD_W, y); ctx.stroke(); }

    // Map landmarks & obstacles
    if (mapId === 'desert' || mapId === 'alpine') {
      ctx.strokeStyle = mapId === 'alpine' ? '#8c9eb0' : '#58544e';
      ctx.lineWidth = 30;
      ctx.beginPath(); ctx.moveTo(240, 240); ctx.lineTo(960, 680); ctx.lineTo(1580, 1020); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(960, 680); ctx.lineTo(1560, 220); ctx.stroke();
    } else if (mapId === 'urban') {
      ctx.fillStyle = '#3a3d43';
      ctx.fillRect(0, 640, WORLD_W, 84);
      ctx.fillRect(940, 0, 84, WORLD_H);
    }

    for (const o of MAP_OBSTACLES[mapId] || []) {
      if (o.kind === 'DeepWater') {
        ctx.fillStyle = '#1f6da8';
        ctx.fillRect(o.x, o.y, o.w, o.h);
      } else if (o.kind === 'AlpineRidge') {
        ctx.fillStyle = '#4c5d72';
        ctx.fillRect(o.x, o.y, o.w, o.h);
        ctx.fillStyle = '#e8f3fc';
        ctx.fillRect(o.x + 20, o.y + 16, o.w - 40, o.h * 0.34);
      } else if (o.kind === 'CityBlock') {
        ctx.fillStyle = '#535863';
        ctx.fillRect(o.x, o.y, o.w, o.h);
        ctx.fillStyle = '#3f434c';
        ctx.fillRect(o.x + 10, o.y + 10, o.w - 20, o.h - 20);
      } else {
        ctx.fillStyle = '#7e6340';
        ctx.fillRect(o.x, o.y, o.w, o.h);
      }
    }
    if (mapId === 'rivers') {
      for (const [bx, by, bw, bh] of [[895, 255, 130, 70], [888, 645, 130, 80], [915, 1035, 130, 70]]) {
        ctx.fillStyle = '#73706a';
        ctx.fillRect(bx, by, bw, bh);
        ctx.fillStyle = '#c4ae42';
        ctx.fillRect(bx, by, bw, 4);
        ctx.fillRect(bx, by + bh - 4, bw, 4);
      }
    }

    // Tank treads & blast craters
    for (const tr of treads) {
      const a = (1 - tr.age / 12) * 0.3;
      const px = -Math.sin(tr.a) * tr.hw;
      const py = Math.cos(tr.a) * tr.hw;
      ctx.strokeStyle = mapId === 'alpine' ? `rgba(60,80,105,${a})` : `rgba(40,32,20,${a})`;
      ctx.lineWidth = 3;
      ctx.beginPath(); ctx.moveTo(tr.x + px - Math.cos(tr.a) * 4, tr.y + py - Math.sin(tr.a) * 4); ctx.lineTo(tr.x + px + Math.cos(tr.a) * 4, tr.y + py + Math.sin(tr.a) * 4); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(tr.x - px - Math.cos(tr.a) * 4, tr.y - py - Math.sin(tr.a) * 4); ctx.lineTo(tr.x - px + Math.cos(tr.a) * 4, tr.y - py + Math.sin(tr.a) * 4); ctx.stroke();
    }
    for (const c of craters) {
      ctx.fillStyle = `rgba(18,14,10,${(1 - c.age / 35) * 0.4})`;
      ctx.beginPath(); ctx.arc(c.x, c.y, c.r, 0, Math.PI * 2); ctx.fill();
    }

    // Supply piles
    for (const sp of snap.piles) {
      ctx.fillStyle = '#5c4932';
      ctx.fillRect(sp.x - 24, sp.y - 24, 48, 48);
      if (sp.amt > 0) {
        const s = 14 + 24 * (sp.amt / sp.max);
        ctx.fillStyle = '#d9b044';
        ctx.fillRect(sp.x - s / 2, sp.y - s / 2, s, s);
        ctx.fillStyle = '#ffe17a';
        ctx.font = 'bold 11px JetBrains Mono';
        ctx.textAlign = 'center';
        ctx.fillText(`$${sp.amt}`, sp.x, sp.y - 28);
      }
    }

    // Oil Derricks
    for (const d of snap.derricks) {
      const col = d.of ? FACTION_COLORS[d.of] : '#8a8d96';
      ctx.fillStyle = '#3b3e46';
      ctx.fillRect(d.x - 24, d.y - 22, 48, 44);
      ctx.fillStyle = col;
      ctx.fillRect(d.x - 14, d.y - 14, 28, 28);
      ctx.strokeStyle = col;
      ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(d.x, d.y, 34, 0, Math.PI * 2); ctx.stroke();
      ctx.fillStyle = '#f6c945';
      ctx.font = 'bold 11px JetBrains Mono';
      ctx.textAlign = 'center';
      ctx.fillText('OIL', d.x, d.y - 28);
      if (d.cp > 0.02) {
        ctx.fillStyle = '#111';
        ctx.fillRect(d.x - 24, d.y + 26, 48, 6);
        ctx.fillStyle = '#f6c945';
        ctx.fillRect(d.x - 23, d.y + 27, 46 * d.cp, 4);
      }
    }

    // Crates
    for (const c of snap.crates) {
      const col = c.kind === 'Cash' ? '#f6c945' : c.kind === 'Repair' ? '#2ee66b' : '#df6bff';
      ctx.fillStyle = col;
      ctx.fillRect(c.x - 8, c.y - 8, 16, 16);
      ctx.fillStyle = '#111';
      ctx.font = 'bold 11px JetBrains Mono';
      ctx.textAlign = 'center';
      ctx.fillText(c.kind === 'Cash' ? '$' : c.kind === 'Repair' ? '+' : '*', c.x, c.y + 4);
    }

    // Buildings + Live Repair Beams
    for (const b of snap.buildings) {
      const cx = b.x + b.w * 0.5;
      const cy = b.y + b.h * 0.5;
      if (b.o !== clientId && !isVisible(cx, cy)) continue;
      const col = FACTION_COLORS[b.f] || '#888';
      ctx.fillStyle = 'rgba(0,0,0,0.32)';
      ctx.fillRect(b.x + 5, b.y + 5, b.w, b.h);
      ctx.fillStyle = b.hf > 0 ? '#ffffff' : col;
      ctx.fillRect(b.x, b.y, b.w, b.h);
      ctx.strokeStyle = selectedBldId === b.id ? '#2ee66b' : 'rgba(0,0,0,0.5)';
      ctx.lineWidth = selectedBldId === b.id ? 3 : 2;
      ctx.strokeRect(b.x, b.y, b.w, b.h);

      // Type accents
      if (b.t === 'CommandCenter') {
        const ra = frameCount * 0.04;
        ctx.strokeStyle = '#eef5ff';
        ctx.lineWidth = 3;
        ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx + Math.cos(ra) * 18, cy + Math.sin(ra) * 18); ctx.stroke();
      } else if (b.t === 'DefenseTurret') {
        ctx.strokeStyle = '#e0e6f0';
        ctx.lineWidth = 4;
        ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(cx + Math.cos(b.ta) * 20, cy + Math.sin(b.ta) * 20); ctx.stroke();
        if (selectedBldId === b.id) {
          ctx.strokeStyle = 'rgba(56,201,245,0.35)';
          ctx.lineWidth = 1.5;
          ctx.beginPath(); ctx.arc(cx, cy, 250, 0, Math.PI * 2); ctx.stroke();
        }
      } else if (b.t === 'PowerPlant') {
        ctx.fillStyle = '#38c9f5';
        ctx.beginPath(); ctx.arc(b.x + b.w * 0.3, cy, 7, 0, Math.PI * 2); ctx.arc(b.x + b.w * 0.7, cy, 7, 0, Math.PI * 2); ctx.fill();
      }

      // Live green repair beams onto nearby friendly units
      if (b.o === clientId && (b.t === 'WarFactory' || b.t === 'Barracks')) {
        for (const u of snap.units) {
          if (u.tm !== b.tm || u.hp >= u.mhp) continue;
          const isInf = u.t === 'Infantry' || u.t === 'Worker';
          if ((b.t === 'Barracks' && !isInf) || (b.t === 'WarFactory' && isInf)) continue;
          if (Math.hypot(u.x - cx, u.y - cy) <= 135) {
            ctx.strokeStyle = 'rgba(46,230,107,0.75)';
            ctx.lineWidth = 2;
            ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(u.x, u.y); ctx.stroke();
          }
        }
      }

      // Queue progress & health bar
      if (b.q && b.q.length > 0 && b.o === clientId) {
        ctx.fillStyle = '#111';
        ctx.fillRect(b.x, b.y + b.h + 4, b.w, 5);
        ctx.fillStyle = '#38c9f5';
        ctx.fillRect(b.x + 1, b.y + b.h + 5, (b.w - 2) * b.q[0].p, 3);
      }
      if (selectedBldId === b.id && b.hr) {
        ctx.strokeStyle = 'rgba(56,201,245,0.7)';
        ctx.setLineDash([5, 5]);
        ctx.beginPath(); ctx.moveTo(cx, cy); ctx.lineTo(b.rx, b.ry); ctx.stroke();
        ctx.setLineDash([]);
      }
      ctx.fillStyle = '#111';
      ctx.fillRect(b.x, b.y - 9, b.w, 5);
      const hpR = b.hp / b.mhp;
      ctx.fillStyle = hpR < 0.35 ? '#f05248' : hpR < 0.65 ? '#e5a623' : '#2ee66b';
      ctx.fillRect(b.x + 1, b.y - 8, (b.w - 2) * hpR, 3);
    }

    // Selected patrol / movement paths
    for (const u of snap.units) {
      if (!selectedUnitIds.has(u.id)) continue;
      if (u.ptl) {
        ctx.strokeStyle = 'rgba(56,201,245,0.65)';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.moveTo(u.pax, u.pay); ctx.lineTo(u.pbx, u.pby); ctx.stroke();
      } else if (Math.hypot(u.tx - u.x, u.ty - u.y) > 8) {
        ctx.strokeStyle = 'rgba(46,230,107,0.45)';
        ctx.lineWidth = 1.5;
        ctx.beginPath(); ctx.moveTo(u.x, u.y); ctx.lineTo(u.tx, u.ty); ctx.stroke();
      }
    }

    // Units
    for (const u of snap.units) {
      if (u.o !== clientId && !isVisible(u.x, u.y)) continue;
      const col = FACTION_COLORS[u.f] || '#aaa';
      const hs = u.s * 0.5;
      const cos = Math.cos(u.a);
      const sin = Math.sin(u.a);

      // Auras (Overlord, Horde, Heroic, Selection)
      if (u.t === 'Overlord') {
        ctx.strokeStyle = 'rgba(240,95,45,0.28)';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(u.x, u.y, 135, 0, Math.PI * 2); ctx.stroke();
      } else if (u.horde) {
        ctx.strokeStyle = 'rgba(245,58,36,0.6)';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(u.x, u.y, hs + 4, 0, Math.PI * 2); ctx.stroke();
      }
      if (u.vet >= 3) {
        ctx.strokeStyle = 'rgba(246,201,69,0.75)';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(u.x, u.y, hs + 7, 0, Math.PI * 2); ctx.stroke();
      }
      if (selectedUnitIds.has(u.id)) {
        ctx.strokeStyle = '#2ee66b';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(u.x, u.y, hs + 5, 0, Math.PI * 2); ctx.stroke();
      }

      // Silhouette
      ctx.fillStyle = u.hf > 0 ? '#fff' : col;
      if (u.t === 'Infantry') {
        ctx.beginPath(); ctx.arc(u.x, u.y, 7.5, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = '#1b1e26'; ctx.lineWidth = 2.5;
        ctx.beginPath(); ctx.moveTo(u.x, u.y); ctx.lineTo(u.x + cos * 12, u.y + sin * 12); ctx.stroke();
      } else if (u.t === 'Comanche') {
        ctx.fillStyle = 'rgba(0,0,0,0.25)';
        ctx.beginPath(); ctx.arc(u.x + 10, u.y + 12, hs * 0.55, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = col; ctx.lineWidth = 9;
        ctx.beginPath(); ctx.moveTo(u.x - cos * 9, u.y - sin * 9); ctx.lineTo(u.x + cos * 11, u.y + sin * 11); ctx.stroke();
        const rot = frameCount * 0.45;
        ctx.strokeStyle = 'rgba(25,28,34,0.85)'; ctx.lineWidth = 2.5;
        ctx.beginPath(); ctx.moveTo(u.x - Math.cos(rot) * hs * 1.15, u.y - Math.sin(rot) * hs * 1.15); ctx.lineTo(u.x + Math.cos(rot) * hs * 1.15, u.y + Math.sin(rot) * hs * 1.15); ctx.stroke();
      } else {
        ctx.save();
        ctx.translate(u.x, u.y);
        ctx.rotate(u.a);
        ctx.fillStyle = '#1c1f24';
        ctx.fillRect(-hs, -hs * 0.88, u.s, u.s * 0.88);
        ctx.fillStyle = u.hf > 0 ? '#fff' : col;
        ctx.fillRect(-hs * 0.86, -hs * 0.62, u.s * 0.86, u.s * 0.62);
        if (u.t === 'Worker') {
          ctx.fillStyle = '#f6c945';
          ctx.fillRect(-5, -5, 10, 10);
          if (u.wc > 0) { ctx.fillStyle = '#ffe97a'; ctx.fillRect(-3, -3, 6, 6); }
        } else {
          ctx.fillStyle = '#20242c';
          const kick = u.rec * 4;
          ctx.fillRect(-kick, -2.2, hs * 1.25, 4.4);
          if (u.t === 'Paladin') { ctx.fillStyle = '#38c9f5'; ctx.beginPath(); ctx.arc(-2, 0, 4, 0, Math.PI * 2); ctx.fill(); }
          if (u.t === 'Overlord') { ctx.fillStyle = '#f6c945'; ctx.beginPath(); ctx.arc(-4, 0, 5, 0, Math.PI * 2); ctx.fill(); }
        }
        ctx.restore();
      }

      // USA Repair Drone
      if (u.f === 'USA' && (u.t === 'Humvee' || u.t === 'Crusader' || u.t === 'Paladin')) {
        const da = frameCount * 0.08 + u.id;
        const dx = u.x + Math.cos(da) * (hs + 8);
        const dy = u.y + Math.sin(da) * (hs + 8);
        ctx.fillStyle = u.ci >= 3 && u.hp < u.mhp ? '#2ee66b' : '#38c9f5';
        ctx.beginPath(); ctx.arc(dx, dy, 3, 0, Math.PI * 2); ctx.fill();
      }

      // Veterancy stars & HP bar
      for (let v = 0; v < u.vet; v++) {
        ctx.fillStyle = u.vet >= 3 ? '#ff5522' : '#f6c945';
        ctx.fillRect(u.x - hs + v * 7, u.y - hs - 15, 5, 5);
      }
      ctx.fillStyle = '#111';
      ctx.fillRect(u.x - hs, u.y - hs - 9, u.s, 5);
      const hr = u.hp / u.mhp;
      ctx.fillStyle = hr < 0.35 ? '#f05248' : hr < 0.65 ? '#e5a623' : '#2ee66b';
      ctx.fillRect(u.x - hs + 1, u.y - hs - 8, (u.s - 2) * hr, 3);
    }

    // Projectiles
    for (const pr of snap.projectiles) {
      ctx.strokeStyle = pr.k === 'Laser' ? '#38c9f5' : pr.k === 'Rocket' ? '#ff6a26' : '#ffe366';
      ctx.lineWidth = pr.k === 'Shell' ? 3.5 : pr.k === 'Laser' ? 3 : 2;
      ctx.beginPath(); ctx.moveTo(pr.px, pr.py); ctx.lineTo(pr.x, pr.y); ctx.stroke();
    }

    // Active Generals Powers
    for (const ap of snap.powers) {
      if (ap.k === 'SpySatellite') {
        ctx.strokeStyle = 'rgba(56,201,245,0.65)';
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(ap.x, ap.y, ap.r, 0, Math.PI * 2); ctx.stroke();
      } else if (ap.k === 'EmergencyRepair') {
        const fade = 1 - ap.p;
        ctx.strokeStyle = `rgba(46,230,107,${fade})`;
        ctx.fillStyle = `rgba(46,230,107,${fade * 0.18})`;
        ctx.lineWidth = 3;
        ctx.beginPath(); ctx.arc(ap.x, ap.y, ap.r * ap.p, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
      } else if (ap.k === 'FactionStrike') {
        if (ap.f === 'USA') {
          const bx = ap.x + Math.cos(ap.p * Math.PI * 2) * 32;
          const by = ap.y + Math.sin(ap.p * Math.PI * 2) * 24;
          ctx.strokeStyle = 'rgba(56,201,245,0.85)';
          ctx.lineWidth = 18;
          ctx.beginPath(); ctx.moveTo(bx, camY); ctx.lineTo(bx, by); ctx.stroke();
          ctx.strokeStyle = '#ffffff';
          ctx.lineWidth = 5;
          ctx.beginPath(); ctx.moveTo(bx, camY); ctx.lineTo(bx, by); ctx.stroke();
        } else {
          ctx.strokeStyle = 'rgba(255,110,28,0.85)';
          ctx.lineWidth = 3;
          ctx.beginPath(); ctx.arc(ap.x, ap.y, 24 + ((ap.p * 4) % 1) * 100, 0, Math.PI * 2); ctx.stroke();
        }
      }
    }

    // Local transient FX (explosions, laser intercepts, order rings, popups)
    for (const ef of localEffects) {
      const a = ef.life / ef.maxLife;
      if (ef.kind === 'Explosion') {
        ctx.fillStyle = `rgba(255,140,24,${a * 0.7})`;
        ctx.beginPath(); ctx.arc(ef.x, ef.y, ef.r * (1.2 - a * 0.5), 0, Math.PI * 2); ctx.fill();
      } else if (ef.kind === 'Laser') {
        ctx.strokeStyle = `rgba(56,201,245,${a})`;
        ctx.lineWidth = 3;
        ctx.beginPath(); ctx.moveTo(ef.x, ef.y); ctx.lineTo(ef.x2, ef.y2); ctx.stroke();
      } else if (ef.kind === 'Ring') {
        ctx.strokeStyle = ef.color;
        ctx.globalAlpha = a;
        ctx.lineWidth = 2;
        ctx.beginPath(); ctx.arc(ef.x, ef.y, 8 + 18 * a, 0, Math.PI * 2); ctx.stroke();
        ctx.globalAlpha = 1;
      } else if (ef.kind === 'Popup') {
        ctx.fillStyle = ef.color;
        ctx.globalAlpha = Math.min(1, a * 1.5);
        ctx.font = 'bold 12px JetBrains Mono';
        ctx.textAlign = 'center';
        ctx.fillText(ef.text, ef.x, ef.y - (1 - a) * 24);
        ctx.globalAlpha = 1;
      }
    }

    // Building placement ghost
    if (placingBld) {
      const [bw, bh] = BLD_SIZES[placingBld];
      const wx = mouseX + camX;
      const wy = mouseY + camY;
      ctx.fillStyle = 'rgba(46,230,107,0.35)';
      ctx.strokeStyle = '#2ee66b';
      ctx.lineWidth = 2;
      ctx.fillRect(wx - bw / 2, wy - bh / 2, bw, bh);
      ctx.strokeRect(wx - bw / 2, wy - bh / 2, bw, bh);
      if (placingBld === 'DefenseTurret') {
        ctx.strokeStyle = 'rgba(56,201,245,0.45)';
        ctx.beginPath(); ctx.arc(wx, wy, 250, 0, Math.PI * 2); ctx.stroke();
      }
    }

    // Stacks Realtime Whisper Tactical Map Pings
    for (const tp of teamPings) {
      const fade = tp.life / tp.maxLife;
      const pulseR = 12 + ((1 - (tp.life % 1)) * 34);
      ctx.strokeStyle = `rgba(229,166,35,${fade})`;
      ctx.lineWidth = 3;
      ctx.beginPath(); ctx.arc(tp.x, tp.y, pulseR, 0, Math.PI * 2); ctx.stroke();
      ctx.fillStyle = `rgba(229,166,35,${fade})`;
      ctx.font = 'bold 11px JetBrains Mono';
      ctx.textAlign = 'center';
      ctx.fillText(`${tp.label}: ${tp.from}`, tp.x, tp.y - 18);
    }

    // Hover tactical counter / flank badge on visible enemy units!
    const hwx = mouseX + camX;
    const hwy = mouseY + camY;
    const meNow = getMe();
    if (meNow && selectedUnitIds.size > 0) {
      const hov = snap.units.find((u) => u.tm !== meNow.team && isVisible(u.x, u.y) && Math.hypot(u.x - hwx, u.y - hwy) <= Math.max(18, u.s * 0.7));
      if (hov) {
        const myUnit = snap.units.find((u) => selectedUnitIds.has(u.id) && u.t !== 'Worker');
        let tag = `${hov.f} ${hov.t.toUpperCase()} (${hov.hp}/${hov.mhp})`;
        if (myUnit) {
          const dx = hov.x - myUnit.x;
          const dy = hov.y - myUnit.y;
          const len = Math.hypot(dx, dy) || 1;
          const dot = (dx / len) * Math.cos(hov.a) + (dy / len) * Math.sin(hov.a);
          if (hov.t !== 'Infantry' && hov.t !== 'Worker' && !hov.air && dot > 0.45) tag += ' [FLANK +35%]';
        }
        ctx.font = 'bold 11px JetBrains Mono';
        const tw = ctx.measureText(tag).width + 14;
        ctx.fillStyle = 'rgba(11,13,17,0.92)';
        ctx.fillRect(hov.x - tw * 0.5, hov.y - hov.s * 0.5 - 32, tw, 18);
        ctx.fillStyle = '#f05248';
        ctx.fillRect(hov.x - tw * 0.5, hov.y - hov.s * 0.5 - 32, tw, 2);
        ctx.fillStyle = '#eef1f6';
        ctx.textAlign = 'center';
        ctx.fillText(tag, hov.x, hov.y - hov.s * 0.5 - 19);
      }
    }

    // Drag selection box
    if (dragBox) {
      const x = Math.min(dragBox.x1, dragBox.x2);
      const y = Math.min(dragBox.y1, dragBox.y2);
      ctx.fillStyle = 'rgba(46,230,107,0.16)';
      ctx.strokeStyle = '#2ee66b';
      ctx.lineWidth = 1.5;
      ctx.fillRect(x, y, Math.abs(dragBox.x2 - dragBox.x1), Math.abs(dragBox.y2 - dragBox.y1));
      ctx.strokeRect(x, y, Math.abs(dragBox.x2 - dragBox.x1), Math.abs(dragBox.y2 - dragBox.y1));
    }

    ctx.restore();

    // Targeting mode reticle (screen space)
    if (modeCursor) {
      const col = modeCursor === 'EmergencyRepair' ? '#2ee66b' : modeCursor === 'SpySatellite' || modeCursor === 'patrol' ? '#38c9f5' : '#f05248';
      const rad = modeCursor === 'EmergencyRepair' ? 210 : modeCursor === 'FactionStrike' ? 72 : 24;
      ctx.strokeStyle = col;
      ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(mouseX, mouseY, rad, 0, Math.PI * 2); ctx.stroke();
    }

    // Ambient biome weather
    if (mapId === 'alpine') {
      ctx.fillStyle = 'rgba(240,248,255,0.55)';
      for (let i = 0; i < 24; i++) {
        const fx = (i * 97 + snap.time * (22 + (i % 4) * 5)) % w;
        const fy = (i * 63 + snap.time * (36 + (i % 3) * 8)) % h;
        ctx.beginPath(); ctx.arc(fx, fy, 1.8, 0, Math.PI * 2); ctx.fill();
      }
    }
  }

  function drawMinimap() {
    const mw = mmCanvas.width;
    const mh = mmCanvas.height;
    const sx = mw / WORLD_W;
    const sy = mh / WORLD_H;
    const bgMap = { desert: '#6b5c3d', rivers: '#3a552e', urban: '#484b52', alpine: '#99aec2' };
    mmCtx.fillStyle = bgMap[snap.mapId] || '#555';
    mmCtx.fillRect(0, 0, mw, mh);

    for (const o of MAP_OBSTACLES[snap.mapId] || []) {
      mmCtx.fillStyle = o.kind === 'DeepWater' ? '#1f6da8' : '#3d4654';
      mmCtx.fillRect(o.x * sx, o.y * sy, Math.max(2, o.w * sx), Math.max(2, o.h * sy));
    }
    for (const d of snap.derricks) {
      mmCtx.fillStyle = d.of ? FACTION_COLORS[d.of] : '#f6c945';
      mmCtx.fillRect(d.x * sx - 3, d.y * sy - 3, 6, 6);
    }
    for (const b of snap.buildings) {
      if (b.o !== clientId && !isVisible(b.x + b.w * 0.5, b.y + b.h * 0.5)) continue;
      mmCtx.fillStyle = FACTION_COLORS[b.f] || '#fff';
      mmCtx.fillRect((b.x + b.w * 0.5) * sx - 3, (b.y + b.h * 0.5) * sy - 3, 6, 6);
    }
    for (const u of snap.units) {
      if (u.o !== clientId && !isVisible(u.x, u.y)) continue;
      mmCtx.fillStyle = FACTION_COLORS[u.f] || '#fff';
      mmCtx.fillRect(u.x * sx - 1.5, u.y * sy - 1.5, 3, 3);
    }
    for (const ap of snap.powers) {
      mmCtx.strokeStyle = ap.k === 'EmergencyRepair' ? '#2ee66b' : ap.k === 'SpySatellite' ? '#38c9f5' : '#ff7b24';
      mmCtx.lineWidth = 1.5;
      mmCtx.beginPath(); mmCtx.arc(ap.x * sx, ap.y * sy, ap.r * sx, 0, Math.PI * 2); mmCtx.stroke();
    }
    for (const tp of teamPings) {
      mmCtx.strokeStyle = '#e5a623';
      mmCtx.lineWidth = 2;
      mmCtx.beginPath(); mmCtx.arc(tp.x * sx, tp.y * sy, 6 + (1 - (tp.life % 1)) * 10, 0, Math.PI * 2); mmCtx.stroke();
    }
    // Viewport rectangle
    mmCtx.strokeStyle = '#ffffff';
    mmCtx.lineWidth = 1.2;
    mmCtx.strokeRect(camX * sx, camY * sy, canvas.width * sx, canvas.height * sy);
  }

  connect();
  requestAnimationFrame(renderLoop);
})();
