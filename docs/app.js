(() => {
  const root = document.documentElement;
  const savedTheme = localStorage.getItem('generals-theme');
  if (savedTheme === 'light' || savedTheme === 'dark') {
    root.setAttribute('data-theme', savedTheme);
  }

  const themeToggle = document.getElementById('theme-toggle');
  if (themeToggle) {
    themeToggle.addEventListener('click', () => {
      const next = root.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
      root.setAttribute('data-theme', next);
      localStorage.setItem('generals-theme', next);
    });
  }

  function wireTabs(tabSelector, panelSelector, attr) {
    const tabs = document.querySelectorAll(tabSelector);
    const panels = document.querySelectorAll(panelSelector);
    tabs.forEach((tab) => {
      tab.addEventListener('click', () => {
        const key = tab.getAttribute(attr);
        tabs.forEach((t) => {
          const active = t === tab;
          t.classList.toggle('is-active', active);
          t.setAttribute('aria-selected', String(active));
        });
        panels.forEach((p) => {
          const match = p.getAttribute(attr + '-panel') === key || p.getAttribute('data-panel') === key;
          p.hidden = !match;
          p.classList.toggle('is-active', match);
        });
      });
    });
  }

  wireTabs('.faction-tab', '.faction-panel', 'data-faction');
  wireTabs('.cmd-tab', '.cmd-grid', 'data-cmd');

  // Interactive 4-Map Tactical Schematic Explorer
  const MAPS = {
    desert: {
      title: 'Desert Fury',
      biome: 'Arid Highway Basin',
      desc: 'Wide armored maneuvers along central desert highways framed by twin rock mesas. Ideal for fast flanking raids and rear-armor ambushes.',
      chokes: '2 Rock Mesas, 3 Highway Intersections',
      weather: 'Golden sand gusts, drifting cloud shadows, dusty treads',
      bg: '#6d5e3d',
      grid: 'rgba(255,235,190,0.08)',
      features: [
        '<line x1="60" y1="60" x2="240" y2="170" stroke="#4b4740" stroke-width="10" />',
        '<line x1="240" y1="170" x2="395" y2="255" stroke="#4b4740" stroke-width="10" />',
        '<line x1="240" y1="170" x2="390" y2="55" stroke="#4b4740" stroke-width="9" />',
        '<rect x="152" y="97" width="22" height="16" rx="3" fill="#8b6b46" stroke="#3b2c1a" stroke-width="1.5" />',
        '<rect x="307" y="212" width="23" height="17" rx="3" fill="#8b6b46" stroke="#3b2c1a" stroke-width="1.5" />',
      ],
    },
    rivers: {
      title: 'Twin Rivers',
      biome: 'Riverfront Chokepoints',
      desc: 'A deep north-south river splits the valley, funneling armor across three steel bridges while helicopters vault directly over enemy lines.',
      chokes: '3 Steel Bridges (North, Center, South)',
      weather: 'Flowing river currents and sunlit water sparkles',
      bg: '#3f5a33',
      grid: 'rgba(210,255,210,0.08)',
      features: [
        '<rect x="232" y="0" width="16" height="64" fill="#1e6ba8" />',
        '<rect x="230" y="81" width="16" height="80" fill="#1e6ba8" />',
        '<rect x="230" y="181" width="16" height="78" fill="#1e6ba8" />',
        '<rect x="237" y="276" width="16" height="74" fill="#1e6ba8" />',
        '<rect x="223" y="64" width="33" height="17" fill="#8a8579" stroke="#e5a623" stroke-width="1.5" />',
        '<rect x="222" y="161" width="33" height="20" fill="#8a8579" stroke="#e5a623" stroke-width="1.5" />',
        '<rect x="228" y="259" width="33" height="17" fill="#8a8579" stroke="#e5a623" stroke-width="1.5" />',
      ],
    },
    urban: {
      title: 'Urban Fortress',
      biome: 'Fortified Metro Grid',
      desc: 'Four concrete city blocks surround a central command square intersected by wide avenues. Close-quarters brawls reward tight formations.',
      chokes: '4 Concrete City Blocks and Central Plaza',
      weather: 'High-contrast urban asphalt and cloud cover',
      bg: '#4b4e54',
      grid: 'rgba(255,255,255,0.06)',
      features: [
        '<rect x="0" y="160" width="500" height="21" fill="#2e3137" />',
        '<rect x="235" y="0" width="21" height="350" fill="#2e3137" />',
        '<rect x="208" y="135" width="75" height="70" fill="#3a3d45" stroke="#646a77" stroke-width="1.5" />',
        '<rect x="160" y="92" width="33" height="24" rx="2" fill="#6b717e" stroke="#22252b" stroke-width="1.5" />',
        '<rect x="298" y="92" width="33" height="24" rx="2" fill="#6b717e" stroke="#22252b" stroke-width="1.5" />',
        '<rect x="160" y="221" width="33" height="24" rx="2" fill="#6b717e" stroke="#22252b" stroke-width="1.5" />',
        '<rect x="298" y="221" width="33" height="24" rx="2" fill="#6b717e" stroke="#22252b" stroke-width="1.5" />',
      ],
    },
    alpine: {
      title: 'Alpine Pass',
      biome: 'Glacial Mountain Valley',
      desc: 'Four snow-capped granite ridges carve North and South flanking passes around a frozen central oil basin. Snow treads expose every ambush.',
      chokes: '4 Glacial Ridges, North/South Passes, Frozen Basin',
      weather: 'Falling alpine snow flurries and crisp snow tracks',
      bg: '#9eb0c4',
      grid: 'rgba(15,28,44,0.1)',
      features: [
        '<line x1="60" y1="60" x2="238" y2="165" stroke="#6d7e92" stroke-width="9" />',
        '<line x1="238" y1="165" x2="395" y2="255" stroke="#6d7e92" stroke-width="9" />',
        '<line x1="238" y1="165" x2="390" y2="55" stroke="#6d7e92" stroke-width="8" />',
        '<circle cx="235" cy="159" r="29" fill="rgba(110,175,215,0.45)" stroke="#eef6ff" stroke-width="1.5" />',
        '<rect x="155" y="85" width="44" height="22" rx="3" fill="#46576c" stroke="#eef6ff" stroke-width="1.5" />',
        '<rect x="265" y="82" width="44" height="22" rx="3" fill="#46576c" stroke="#eef6ff" stroke-width="1.5" />',
        '<rect x="152" y="209" width="46" height="22" rx="3" fill="#46576c" stroke="#eef6ff" stroke-width="1.5" />',
        '<rect x="265" y="211" width="46" height="22" rx="3" fill="#46576c" stroke="#eef6ff" stroke-width="1.5" />',
      ],
    },
  };

  function renderMapSchematic(key) {
    const m = MAPS[key];
    const svg = document.getElementById('map-schematic');
    if (!m || !svg) return;
    svg.setAttribute('aria-label', 'Tactical schematic of ' + m.title);
    const gridLines = [];
    for (let x = 50; x < 500; x += 50) {
      gridLines.push('<line x1="' + x + '" y1="0" x2="' + x + '" y2="350" stroke="' + m.grid + '" stroke-width="1" />');
    }
    for (let y = 50; y < 350; y += 50) {
      gridLines.push('<line x1="0" y1="' + y + '" x2="500" y2="' + y + '" stroke="' + m.grid + '" stroke-width="1" />');
    }
    const common = [
      // Bases (USA blue top-left, AI rivals top-right & bottom-right)
      '<rect x="28" y="32" width="42" height="34" rx="4" fill="rgba(42,118,226,0.38)" stroke="#4ea1ff" stroke-width="1.8" />',
      '<text x="49" y="53" text-anchor="middle" fill="#eef5ff" font-family="JetBrains Mono,monospace" font-size="9" font-weight="700">HQ</text>',
      '<rect x="392" y="32" width="42" height="34" rx="4" fill="rgba(220,164,34,0.34)" stroke="#e5a623" stroke-width="1.8" />',
      '<text x="413" y="53" text-anchor="middle" fill="#fff6dc" font-family="JetBrains Mono,monospace" font-size="9" font-weight="700">AI 2</text>',
      '<rect x="392" y="250" width="42" height="34" rx="4" fill="rgba(218,58,48,0.36)" stroke="#f05a4f" stroke-width="1.8" />',
      '<text x="413" y="271" text-anchor="middle" fill="#ffe9e7" font-family="JetBrains Mono,monospace" font-size="9" font-weight="700">AI 1</text>',
      // Oil Derricks (gold diamond markers)
      '<circle cx="185" cy="52" r="9" fill="#12161f" stroke="#e5a623" stroke-width="2" />',
      '<text x="185" y="55" text-anchor="middle" fill="#e5a623" font-family="JetBrains Mono,monospace" font-size="8" font-weight="700">OIL</text>',
      '<circle cx="285" cy="295" r="9" fill="#12161f" stroke="#e5a623" stroke-width="2" />',
      '<text x="285" y="298" text-anchor="middle" fill="#e5a623" font-family="JetBrains Mono,monospace" font-size="8" font-weight="700">OIL</text>',
      // Supply Piles
      '<circle cx="97" cy="112" r="5" fill="#f3c246" stroke="#111" stroke-width="1" />',
      '<circle cx="245" cy="172" r="6" fill="#f3c246" stroke="#111" stroke-width="1" />',
      '<circle cx="160" cy="265" r="5" fill="#f3c246" stroke="#111" stroke-width="1" />',
      '<circle cx="335" cy="285" r="5" fill="#f3c246" stroke="#111" stroke-width="1" />',
      '<circle cx="338" cy="85" r="5" fill="#f3c246" stroke="#111" stroke-width="1" />',
    ];
    svg.innerHTML =
      '<rect width="500" height="350" fill="' + m.bg + '" />' +
      gridLines.join('') +
      m.features.join('') +
      common.join('');

    const set = (id, val) => {
      const el = document.getElementById(id);
      if (el) el.textContent = val;
    };
    set('map-biome', m.biome);
    set('map-title', m.title);
    set('map-desc', m.desc);
    set('map-chokes', m.chokes);
    set('map-weather', m.weather);
  }

  const mapTabs = document.querySelectorAll('.map-tab');
  mapTabs.forEach((tab) => {
    tab.addEventListener('click', () => {
      const key = tab.getAttribute('data-map');
      mapTabs.forEach((t) => {
        const active = t === tab;
        t.classList.toggle('is-active', active);
        t.setAttribute('aria-selected', String(active));
      });
      renderMapSchematic(key);
    });
  });
  renderMapSchematic('desert');

  // Stacks Realtime SSE live lobby indicator (gracefully hidden on static-only hosts like GitHub Pages)
  const livePill = document.getElementById('live-status-pill');
  const liveText = document.getElementById('live-status-text');
  if (livePill && liveText && typeof EventSource !== 'undefined' && location.protocol.startsWith('http')) {
    try {
      const es = new EventSource('/api/stream/lobby');
      es.onmessage = (ev) => {
        try {
          const msg = JSON.parse(ev.data);
          if (msg.data && typeof msg.data.onlinePlayers === 'number') {
            const p = msg.data.onlinePlayers;
            const r = Array.isArray(msg.data.rooms) ? msg.data.rooms.length : 0;
            liveText.textContent = `Stacks Realtime Live: ${p} Online | ${r} Active ${r === 1 ? 'Room' : 'Rooms'}`;
            livePill.hidden = false;
          }
        } catch (_) {}
      };
      es.onerror = () => {
        es.close();
      };
    } catch (_) {}
  }

  const copyBtn = document.getElementById('copy-install');
  if (copyBtn) {
    copyBtn.addEventListener('click', async () => {
      const text = copyBtn.getAttribute('data-copy') || '';
      try {
        await navigator.clipboard.writeText(text);
        copyBtn.textContent = 'Copied';
        setTimeout(() => {
          copyBtn.textContent = 'Copy command';
        }, 1800);
      } catch (_) {
        copyBtn.textContent = 'Copy manually';
      }
    });
  }

  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const revealTargets = document.querySelectorAll('.bento-cell, .stack-layer, .install-box');
  if (!reduced && 'IntersectionObserver' in window) {
    const observer = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-visible');
            observer.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.12 }
    );
    revealTargets.forEach((el) => {
      el.classList.add('reveal');
      observer.observe(el);
    });
  }
})();
