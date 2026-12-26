// Authoritative Multiplayer RTS Simulation Engine for C&C Generals: Zero Hour (Home Runtime)
// Runs on the Home JS/TS runtime at 20 Hz and streams compact snapshots to all connected WebSocket clients.

export type Faction = 'USA' | 'China' | 'GLA';
export type MapId = 'desert' | 'rivers' | 'urban' | 'alpine';
export type Difficulty = 'Easy' | 'Normal' | 'Hard';
export type MatchMode = 'solo' | 'pvp1v1' | 'ffa3' | 'coop2v1';
export type Formation = 'Line' | 'Wedge' | 'Dispersed';
export type UnitType =
  | 'Infantry'
  | 'Worker'
  | 'Humvee'
  | 'Crusader'
  | 'Paladin'
  | 'Comanche'
  | 'Battlemaster'
  | 'Overlord'
  | 'Technical'
  | 'Scorpion'
  | 'QuadCannon';
export type BuildingType =
  | 'CommandCenter'
  | 'PowerPlant'
  | 'Barracks'
  | 'WarFactory'
  | 'SupplyCenter'
  | 'DefenseTurret';
export type PowerKind = 'SpySatellite' | 'EmergencyRepair' | 'FactionStrike';
export type CrateKind = 'Cash' | 'Repair' | 'Salvage';

export const WORLD_WIDTH = 2000;
export const WORLD_HEIGHT = 1400;
export const ARMOR_UPGRADE_COST = 1000;
export const WEAPON_UPGRADE_COST = 1200;
export const SUPPLY_UPGRADE_COST = 900;

export interface UnitStats {
  size: number;
  speed: number;
  health: number;
  damage: number;
  range: number;
  vision: number;
  cooldown: number;
  buildTime: number;
  cost: number;
  projectile: 'Bullet' | 'Shell' | 'Rocket' | 'Laser';
  splash: number;
  isAircraft: boolean;
}

export interface BuildingStats {
  width: number;
  height: number;
  health: number;
  cost: number;
  buildTime: number;
  power: number;
  vision: number;
}

export interface MapObstacle {
  x: number;
  y: number;
  w: number;
  h: number;
  kind: 'RockMesa' | 'DeepWater' | 'CityBlock' | 'AlpineRidge';
}

export function getUnitStats(type: UnitType, faction: Faction): UnitStats {
  const base: Record<UnitType, UnitStats> = {
    Infantry: { size: 20, speed: 68, health: 65, damage: 9, range: 125, vision: 190, cooldown: 0.65, buildTime: 4.0, cost: 200, projectile: 'Bullet', splash: 0, isAircraft: false },
    Humvee: { size: 28, speed: 135, health: 110, damage: 14, range: 155, vision: 230, cooldown: 0.55, buildTime: 6.0, cost: 550, projectile: 'Bullet', splash: 0, isAircraft: false },
    Crusader: { size: 34, speed: 92, health: 180, damage: 28, range: 165, vision: 210, cooldown: 1.15, buildTime: 9.0, cost: 800, projectile: 'Shell', splash: 12, isAircraft: false },
    Paladin: { size: 38, speed: 82, health: 250, damage: 38, range: 180, vision: 220, cooldown: 1.10, buildTime: 13.0, cost: 1100, projectile: 'Laser', splash: 16, isAircraft: false },
    Comanche: { size: 34, speed: 155, health: 140, damage: 24, range: 190, vision: 280, cooldown: 0.85, buildTime: 12.0, cost: 1200, projectile: 'Rocket', splash: 22, isAircraft: true },
    Battlemaster: { size: 36, speed: 88, health: 195, damage: 30, range: 160, vision: 200, cooldown: 1.15, buildTime: 9.0, cost: 800, projectile: 'Shell', splash: 14, isAircraft: false },
    Overlord: { size: 46, speed: 64, health: 380, damage: 58, range: 190, vision: 220, cooldown: 1.35, buildTime: 18.0, cost: 1800, projectile: 'Shell', splash: 26, isAircraft: false },
    Technical: { size: 28, speed: 148, health: 95, damage: 13, range: 145, vision: 230, cooldown: 0.50, buildTime: 5.0, cost: 450, projectile: 'Bullet', splash: 0, isAircraft: false },
    Scorpion: { size: 32, speed: 104, health: 145, damage: 25, range: 160, vision: 210, cooldown: 1.05, buildTime: 7.5, cost: 600, projectile: 'Rocket', splash: 14, isAircraft: false },
    QuadCannon: { size: 32, speed: 98, health: 130, damage: 16, range: 175, vision: 230, cooldown: 0.42, buildTime: 7.5, cost: 700, projectile: 'Bullet', splash: 0, isAircraft: false },
    Worker: { size: 26, speed: 74, health: 110, damage: 0, range: 0, vision: 170, cooldown: 1.0, buildTime: 7.0, cost: 400, projectile: 'Bullet', splash: 0, isAircraft: false },
  };
  const s = { ...base[type] };
  if (faction === 'USA') s.vision *= 1.08;
  else if (faction === 'China') s.health = Math.round(s.health * 1.06);
  else if (faction === 'GLA') s.speed *= 1.08;
  return s;
}

export function getBuildingStats(type: BuildingType): BuildingStats {
  switch (type) {
    case 'CommandCenter': return { width: 96, height: 84, health: 2200, cost: 2000, buildTime: 16, power: 2, vision: 290 };
    case 'PowerPlant': return { width: 64, height: 60, health: 650, cost: 500, buildTime: 7, power: 10, vision: 190 };
    case 'Barracks': return { width: 72, height: 64, health: 900, cost: 600, buildTime: 9, power: -2, vision: 210 };
    case 'WarFactory': return { width: 92, height: 74, health: 1350, cost: 1000, buildTime: 12, power: -3, vision: 220 };
    case 'SupplyCenter': return { width: 82, height: 64, health: 850, cost: 800, buildTime: 10, power: -1, vision: 210 };
    case 'DefenseTurret': return { width: 48, height: 48, health: 700, cost: 700, buildTime: 8, power: -3, vision: 260 };
  }
}

export function getWarFactoryRoster(faction: Faction): UnitType[] {
  if (faction === 'USA') return ['Humvee', 'Crusader', 'Paladin', 'Comanche'];
  if (faction === 'China') return ['Battlemaster', 'QuadCannon', 'Overlord', 'Worker'];
  return ['Technical', 'Scorpion', 'QuadCannon', 'Worker'];
}

export function getMapObstacles(mapId: MapId): MapObstacle[] {
  if (mapId === 'desert') {
    return [
      { x: 610, y: 390, w: 84, h: 58, kind: 'RockMesa' },
      { x: 1230, y: 850, w: 88, h: 62, kind: 'RockMesa' },
    ];
  }
  if (mapId === 'rivers') {
    return [
      { x: 928, y: 0, w: 64, h: 255, kind: 'DeepWater' },
      { x: 918, y: 325, w: 64, h: 320, kind: 'DeepWater' },
      { x: 918, y: 725, w: 64, h: 310, kind: 'DeepWater' },
      { x: 948, y: 1105, w: 64, h: 295, kind: 'DeepWater' },
    ];
  }
  if (mapId === 'urban') {
    return [
      { x: 640, y: 370, w: 130, h: 95, kind: 'CityBlock' },
      { x: 1190, y: 370, w: 130, h: 95, kind: 'CityBlock' },
      { x: 640, y: 885, w: 130, h: 95, kind: 'CityBlock' },
      { x: 1190, y: 885, w: 130, h: 95, kind: 'CityBlock' },
    ];
  }
  return [
    { x: 620, y: 340, w: 175, h: 86, kind: 'AlpineRidge' },
    { x: 1060, y: 330, w: 175, h: 86, kind: 'AlpineRidge' },
    { x: 610, y: 835, w: 185, h: 86, kind: 'AlpineRidge' },
    { x: 1060, y: 845, w: 185, h: 86, kind: 'AlpineRidge' },
  ];
}

export function overlapsObstacle(mapId: MapId, x: number, y: number, w: number, h: number, pad = 0): boolean {
  for (const o of getMapObstacles(mapId)) {
    if (x - pad < o.x + o.w && x + w + pad > o.x && y - pad < o.y + o.h && y + h + pad > o.y) {
      return true;
    }
  }
  return false;
}

export function getDamageMultiplier(attacker: UnitType, target: UnitType): number {
  if (attacker === 'Infantry') {
    if (target === 'Overlord' || target === 'Paladin') return 0.45;
    if (target === 'Crusader' || target === 'Battlemaster' || target === 'Scorpion') return 0.65;
    if (target === 'Infantry' || target === 'Worker') return 1.15;
    return 1.0;
  }
  if (attacker === 'Humvee' || attacker === 'Technical' || attacker === 'QuadCannon') {
    if (target === 'Infantry' || target === 'Worker' || target === 'Comanche') return 1.45;
    if (target === 'Overlord' || target === 'Paladin') return 0.55;
    return 0.9;
  }
  if (attacker === 'Crusader' || attacker === 'Battlemaster' || attacker === 'Scorpion') {
    if (target === 'Crusader' || target === 'Battlemaster' || target === 'Scorpion' || target === 'Humvee' || target === 'Technical') return 1.25;
    if (target === 'Infantry') return 0.85;
    if (target === 'Comanche') return 0.5;
    return 1.0;
  }
  if (attacker === 'Paladin' || attacker === 'Overlord') {
    if (target === 'Crusader' || target === 'Battlemaster' || target === 'Scorpion' || target === 'Paladin' || target === 'Overlord') return 1.3;
    if (target === 'Infantry') return 1.1;
    return 1.0;
  }
  if (attacker === 'Comanche') {
    if (target === 'QuadCannon') return 0.75;
    if (target === 'Crusader' || target === 'Battlemaster' || target === 'Overlord' || target === 'Paladin') return 1.25;
    return 1.1;
  }
  return 1.0;
}

export function getDirectionalArmorMultiplier(ax: number, ay: number, target: SimUnit): number {
  if (target.type === 'Infantry' || target.type === 'Worker' || target.isAircraft) return 1.0;
  const dx = target.x - ax;
  const dy = target.y - ay;
  const len = Math.hypot(dx, dy);
  if (len < 1) return 1.0;
  const dot = (dx / len) * Math.cos(target.angle) + (dy / len) * Math.sin(target.angle);
  return dot > 0.45 ? 1.35 : 1.0;
}

export interface PlayerSlotConfig {
  id: string;
  name: string;
  faction: Faction;
  team: number;
  isAI: boolean;
}

export interface SimPlayer {
  id: string;
  name: string;
  faction: Faction;
  team: number;
  isAI: boolean;
  money: number;
  powerNet: number;
  armorUpgraded: boolean;
  weaponUpgraded: boolean;
  supplyUpgraded: boolean;
  xp: number;
  rank: number;
  kills: number;
  losses: number;
  flanks: number;
  razed: number;
  earned: number;
  spyCd: number;
  repairCd: number;
  strikeCd: number;
  formation: Formation;
  alive: boolean;
  aiThinkTimer: number;
  aiAttackTimer: number;
  aiIncomeTimer: number;
  aiOilTimer: number;
  aiStep: number;
  aiWaves: number;
}

export interface SimUnit {
  id: number;
  ownerId: string;
  faction: Faction;
  team: number;
  type: UnitType;
  x: number;
  y: number;
  tx: number;
  ty: number;
  angle: number;
  size: number;
  speed: number;
  hp: number;
  maxHp: number;
  dmg: number;
  baseDmg: number;
  range: number;
  vision: number;
  cooldown: number;
  attackTimer: number;
  pdlTimer: number;
  recoil: number;
  hitFlash: number;
  combatIdle: number;
  horde: boolean;
  attackMove: boolean;
  amx: number;
  amy: number;
  patrol: boolean;
  pax: number;
  pay: number;
  pbx: number;
  pby: number;
  patrolToB: boolean;
  hold: boolean;
  forcedUnitId: number | null;
  forcedBldId: number | null;
  kills: number;
  vet: number;
  isAircraft: boolean;
  // Worker economy fields
  wState: 'Idle' | 'ToSupply' | 'Harvesting' | 'Returning';
  wPileId: number | null;
  wCarry: number;
  wTimer: number;
}

export interface SimBuilding {
  id: number;
  ownerId: string;
  faction: Faction;
  team: number;
  type: BuildingType;
  x: number;
  y: number;
  w: number;
  h: number;
  hp: number;
  maxHp: number;
  repairing: boolean;
  rallyX: number;
  rallyY: number;
  hasRally: boolean;
  turretAngle: number;
  attackTimer: number;
  hitFlash: number;
  queue: Array<{ unitType: UnitType; progress: number; buildTime: number; cost: number }>;
}

export interface SimProjectile {
  id: number;
  ownerId: string;
  team: number;
  faction: Faction;
  kind: 'Bullet' | 'Shell' | 'Rocket' | 'Laser';
  x: number;
  y: number;
  px: number;
  py: number;
  tx: number;
  ty: number;
  speed: number;
  dmg: number;
  splash: number;
  attackerUnitId: number | null;
  targetUnitId: number | null;
  targetBldId: number | null;
  flank: boolean;
  life: number;
}

export interface SimSupplyPile {
  id: number;
  x: number;
  y: number;
  amount: number;
  maxAmount: number;
}

export interface SimOilDerrick {
  id: number;
  x: number;
  y: number;
  ownerId: string | null;
  ownerFaction: Faction | null;
  capOwnerId: string | null;
  capProgress: number;
  incomeTimer: number;
}

export interface SimCrate {
  id: number;
  x: number;
  y: number;
  kind: CrateKind;
}

export interface SimEffect {
  kind: 'Explosion' | 'Flank' | 'Laser' | 'Spy' | 'Repair' | 'Strike' | 'Popup';
  x: number;
  y: number;
  x2?: number;
  y2?: number;
  r?: number;
  faction?: Faction;
  text?: string;
  color?: string;
}

export interface SimActivePower {
  ownerId: string;
  faction: Faction;
  team: number;
  kind: PowerKind;
  x: number;
  y: number;
  radius: number;
  timer: number;
  maxTimer: number;
  tickTimer: number;
}

export type PlayerCommand =
  | { type: 'move'; unitIds: number[]; x: number; y: number; attackMove?: boolean }
  | { type: 'patrol'; unitIds: number[]; x: number; y: number }
  | { type: 'focus_unit'; unitIds: number[]; targetId: number }
  | { type: 'focus_bld'; unitIds: number[]; targetId: number }
  | { type: 'stop'; unitIds: number[] }
  | { type: 'hold'; unitIds: number[] }
  | { type: 'scatter'; unitIds: number[] }
  | { type: 'retreat'; unitIds: number[]; woundedOnly?: boolean }
  | { type: 'formation'; formation?: Formation }
  | { type: 'train'; bldId: number; unitType: UnitType; batch?: boolean }
  | { type: 'build'; bldType: BuildingType; x: number; y: number }
  | { type: 'rally'; bldId: number; x: number; y: number }
  | { type: 'repair_bld'; bldId: number }
  | { type: 'sell_bld'; bldId: number }
  | { type: 'upgrade'; kind: 'armor' | 'weapon' | 'supply' }
  | { type: 'power'; kind: PowerKind; x: number; y: number }
  | { type: 'surrender' };

const BASE_ANCHORS: Array<{ x: number; y: number; dx: number; dy: number }> = [
  { x: 120, y: 140, dx: 1, dy: 1 },
  { x: 1580, y: 1020, dx: -1, dy: -1 },
  { x: 1580, y: 140, dx: -1, dy: 1 },
];

export class GeneralsMatchSim {
  readonly mapId: MapId;
  readonly difficulty: Difficulty;
  readonly mode: MatchMode;
  tick = 0;
  matchTime = 0;
  winnerTeam: number | null = null;
  winnerName: string | null = null;
  nextId = 1;

  players = new Map<string, SimPlayer>();
  units: SimUnit[] = [];
  buildings: SimBuilding[] = [];
  projectiles: SimProjectile[] = [];
  piles: SimSupplyPile[] = [];
  derricks: SimOilDerrick[] = [];
  crates: SimCrate[] = [];
  activePowers: SimActivePower[] = [];
  frameEvents: SimEffect[] = [];
  crateSpawnTimer = 14;
  crateSeq = 0;

  constructor(mapId: MapId, difficulty: Difficulty, mode: MatchMode, slots: PlayerSlotConfig[]) {
    this.mapId = mapId;
    this.difficulty = difficulty;
    this.mode = mode;

    // Initialize players & starting bases
    slots.forEach((slot, idx) => {
      const startMoney = slot.isAI
        ? (difficulty === 'Easy' ? 1800 : difficulty === 'Normal' ? 2600 : 3800)
        : 5000;
      const p: SimPlayer = {
        id: slot.id,
        name: slot.name,
        faction: slot.faction,
        team: slot.team,
        isAI: slot.isAI,
        money: startMoney,
        powerNet: 0,
        armorUpgraded: false,
        weaponUpgraded: false,
        supplyUpgraded: false,
        xp: 0,
        rank: 1,
        kills: 0,
        losses: 0,
        flanks: 0,
        razed: 0,
        earned: 0,
        spyCd: 0,
        repairCd: 10,
        strikeCd: 18,
        formation: 'Line',
        alive: true,
        aiThinkTimer: 0,
        aiAttackTimer: 0,
        aiIncomeTimer: 0,
        aiOilTimer: 16,
        aiStep: 0,
        aiWaves: 0,
      };
      this.players.set(p.id, p);
      const anchor = BASE_ANCHORS[idx % BASE_ANCHORS.length];
      this.spawnBase(p, anchor.x, anchor.y, anchor.dx, anchor.dy);
    });

    // Supply piles & Oil Derricks
    const cx = mapId === 'rivers' ? 815 : 980;
    const pileCoords: Array<[number, number, number]> = [
      [390, 450, 4500],
      [cx, 690, 6000],
      [640, 1060, 4500],
      [1340, 1140, 4500],
      [1350, 340, 4500],
    ];
    for (const [px, py, amt] of pileCoords) {
      this.piles.push({ id: this.nextId++, x: px, y: py, amount: amt, maxAmount: amt });
    }
    this.derricks.push({ id: this.nextId++, x: 740, y: 210, ownerId: null, ownerFaction: null, capOwnerId: null, capProgress: 0, incomeTimer: 0 });
    this.derricks.push({ id: this.nextId++, x: 1140, y: 1180, ownerId: null, ownerFaction: null, capOwnerId: null, capProgress: 0, incomeTimer: 0 });
    this.crates.push({ id: this.nextId++, x: mapId === 'rivers' ? 1065 : 960, y: 680, kind: 'Cash' });
    this.crates.push({ id: this.nextId++, x: 560, y: 540, kind: 'Salvage' });
    this.crates.push({ id: this.nextId++, x: 1160, y: 580, kind: 'Repair' });

    this.recalcPower();
  }

  private spawnBase(p: SimPlayer, bx: number, by: number, dx: number, dy: number): void {
    this.addBuilding(p, 'CommandCenter', bx, by);
    this.addBuilding(p, 'Barracks', bx + dx * 130, by);
    this.addBuilding(p, 'WarFactory', bx, by + dy * 125);
    this.addBuilding(p, 'SupplyCenter', bx + dx * 130, by + dy * 125);
    if (p.faction !== 'GLA') {
      this.addBuilding(p, 'PowerPlant', bx + dx * 245, by);
    }

    // Starting worker + combat squad
    this.addUnit(p, 'Worker', bx + dx * 150, by + dy * 215);
    const sx = bx + dx * 225;
    const sy = by + dy * 145;
    this.addUnit(p, 'Infantry', sx, sy);
    this.addUnit(p, 'Infantry', sx + 28, sy);
    this.addUnit(p, 'Infantry', sx + 56, sy);
    if (p.faction === 'USA') {
      this.addUnit(p, 'Crusader', sx + 12, sy + 44);
      this.addUnit(p, 'Humvee', sx + 64, sy + 44);
    } else if (p.faction === 'China') {
      this.addUnit(p, 'Battlemaster', sx + 12, sy + 44);
      this.addUnit(p, 'Battlemaster', sx + 64, sy + 44);
    } else {
      this.addUnit(p, 'Scorpion', sx + 12, sy + 44);
      this.addUnit(p, 'Technical', sx + 64, sy + 44);
    }
  }

  addBuilding(p: SimPlayer, type: BuildingType, x: number, y: number): SimBuilding {
    const s = getBuildingStats(type);
    const cx = Math.max(12, Math.min(WORLD_WIDTH - s.width - 12, x));
    const cy = Math.max(12, Math.min(WORLD_HEIGHT - s.height - 12, y));
    const b: SimBuilding = {
      id: this.nextId++,
      ownerId: p.id,
      faction: p.faction,
      team: p.team,
      type,
      x: cx,
      y: cy,
      w: s.width,
      h: s.height,
      hp: s.health,
      maxHp: s.health,
      repairing: false,
      rallyX: cx + s.width + 36,
      rallyY: cy + s.height * 0.5,
      hasRally: false,
      turretAngle: 0,
      attackTimer: 0,
      hitFlash: 0,
      queue: [],
    };
    this.buildings.push(b);
    return b;
  }

  addUnit(p: SimPlayer, type: UnitType, x: number, y: number): SimUnit {
    const s = getUnitStats(type, p.faction);
    const maxHp = p.armorUpgraded ? s.health * 1.25 : s.health;
    const baseDmg = p.weaponUpgraded && s.damage > 0 ? s.damage * 1.25 : s.damage;
    const speed = p.supplyUpgraded && type === 'Worker' ? s.speed * 1.25 : s.speed;
    const ux = Math.max(24, Math.min(WORLD_WIDTH - 24, x));
    const uy = Math.max(24, Math.min(WORLD_HEIGHT - 24, y));
    const u: SimUnit = {
      id: this.nextId++,
      ownerId: p.id,
      faction: p.faction,
      team: p.team,
      type,
      x: ux,
      y: uy,
      tx: ux,
      ty: uy,
      angle: 0,
      size: s.size,
      speed,
      hp: maxHp,
      maxHp,
      dmg: baseDmg,
      baseDmg,
      range: s.range,
      vision: s.vision,
      cooldown: s.cooldown,
      attackTimer: 0,
      pdlTimer: 0,
      recoil: 0,
      hitFlash: 0,
      combatIdle: 4,
      horde: false,
      attackMove: false,
      amx: ux,
      amy: uy,
      patrol: false,
      pax: ux,
      pay: uy,
      pbx: ux,
      pby: uy,
      patrolToB: true,
      hold: false,
      forcedUnitId: null,
      forcedBldId: null,
      kills: 0,
      vet: 0,
      isAircraft: s.isAircraft,
      wState: 'Idle',
      wPileId: null,
      wCarry: 0,
      wTimer: 0,
    };
    if (p.rank >= 3 && type !== 'Worker') {
      this.promoteUnit(u, 2);
    }
    this.units.push(u);
    return u;
  }

  private promoteUnit(u: SimUnit, addKills = 1): boolean {
    u.kills += addKills;
    const nv = u.kills >= 8 ? 3 : u.kills >= 4 ? 2 : u.kills >= 2 ? 1 : 0;
    if (nv > u.vet) {
      u.vet = nv;
      const mult = nv === 3 ? 1.65 : nv === 2 ? 1.40 : 1.20;
      u.dmg = u.baseDmg * mult;
      u.hp = Math.min(u.maxHp, u.hp + u.maxHp * 0.25);
      return true;
    }
    return false;
  }

  private awardXp(p: SimPlayer, amt: number): void {
    p.xp += amt;
    const thresh = [0, 100, 260, 480, 800];
    let nr = 1;
    for (let i = 0; i < thresh.length; i++) {
      if (p.xp >= thresh[i]) nr = i + 1;
    }
    if (nr > p.rank) {
      p.rank = nr;
      if (nr === 2) { p.money += 300; p.earned += 300; }
      else if (nr === 4) { p.money += 600; p.earned += 600; }
      else if (nr === 5) {
        for (const u of this.units) {
          if (u.ownerId === p.id) {
            u.hp = u.maxHp;
            u.baseDmg *= 1.12;
            u.dmg *= 1.12;
          }
        }
      }
      const cc = this.buildings.find((b) => b.ownerId === p.id && b.type === 'CommandCenter');
      if (cc) {
        this.frameEvents.push({ kind: 'Popup', x: cc.x + cc.w * 0.5, y: cc.y - 10, text: `RANK ${nr}!`, color: '#f6c945' });
      }
    }
  }

  applyCommand(playerId: string, cmd: PlayerCommand): void {
    const p = this.players.get(playerId);
    if (!p || !p.alive || this.winnerTeam !== null) return;

    const ownedUnits = (ids: number[]) => {
      const set = new Set(ids);
      return this.units.filter((u) => u.ownerId === playerId && set.has(u.id));
    };

    switch (cmd.type) {
      case 'move': {
        const list = ownedUnits(cmd.unitIds);
        const spacing = p.formation === 'Dispersed' ? 54 : 34;
        const n = list.length;
        list.forEach((u, i) => {
          let ox = 0;
          let oy = 0;
          if (n > 1) {
            if (p.formation === 'Wedge') {
              const rank = Math.floor((i + 1) / 2);
              const side = i % 2 === 1 ? -1 : 1;
              ox = i === 0 ? 0 : side * rank * 32;
              oy = rank * 26;
            } else {
              const cols = Math.min(4, n);
              ox = ((i % cols) - (cols - 1) * 0.5) * spacing;
              oy = Math.floor(i / cols) * spacing;
            }
          }
          u.tx = Math.max(24, Math.min(WORLD_WIDTH - 24, cmd.x + ox));
          u.ty = Math.max(24, Math.min(WORLD_HEIGHT - 24, cmd.y + oy));
          u.attackMove = !!cmd.attackMove;
          u.amx = u.tx;
          u.amy = u.ty;
          u.patrol = false;
          u.hold = false;
          u.forcedUnitId = null;
          u.forcedBldId = null;
          if (u.type === 'Worker') {
            // Check if clicking a supply pile to harvest
            const pile = this.piles.find((sp) => sp.amount > 0 && Math.hypot(sp.x - cmd.x, sp.y - cmd.y) <= 44);
            if (pile) {
              u.wPileId = pile.id;
              u.wState = 'ToSupply';
            } else {
              u.wState = 'Idle';
            }
          }
        });
        break;
      }
      case 'patrol': {
        const list = ownedUnits(cmd.unitIds).filter((u) => u.type !== 'Worker');
        list.forEach((u, i) => {
          const ox = ((i % 4) - 1.5) * 28;
          const oy = Math.floor(i / 4) * 28;
          u.pax = u.x;
          u.pay = u.y;
          u.pbx = Math.max(24, Math.min(WORLD_WIDTH - 24, cmd.x + ox));
          u.pby = Math.max(24, Math.min(WORLD_HEIGHT - 24, cmd.y + oy));
          u.patrol = true;
          u.patrolToB = true;
          u.tx = u.pbx;
          u.ty = u.pby;
          u.attackMove = true;
          u.amx = u.pbx;
          u.amy = u.pby;
          u.hold = false;
          u.forcedUnitId = null;
          u.forcedBldId = null;
        });
        break;
      }
      case 'focus_unit': {
        const target = this.units.find((u) => u.id === cmd.targetId && u.team !== p.team);
        if (!target) return;
        for (const u of ownedUnits(cmd.unitIds)) {
          if (u.type === 'Worker') continue;
          u.forcedUnitId = target.id;
          u.forcedBldId = null;
          u.attackMove = false;
          u.patrol = false;
          u.hold = false;
        }
        break;
      }
      case 'focus_bld': {
        const target = this.buildings.find((b) => b.id === cmd.targetId && b.team !== p.team);
        if (!target) return;
        for (const u of ownedUnits(cmd.unitIds)) {
          if (u.type === 'Worker') continue;
          u.forcedBldId = target.id;
          u.forcedUnitId = null;
          u.attackMove = false;
          u.patrol = false;
          u.hold = false;
        }
        break;
      }
      case 'stop': {
        for (const u of ownedUnits(cmd.unitIds)) {
          u.tx = u.x;
          u.ty = u.y;
          u.attackMove = false;
          u.patrol = false;
          u.forcedUnitId = null;
          u.forcedBldId = null;
        }
        break;
      }
      case 'hold': {
        for (const u of ownedUnits(cmd.unitIds)) {
          if (u.type === 'Worker') continue;
          u.hold = !u.hold;
          if (u.hold) {
            u.tx = u.x;
            u.ty = u.y;
            u.attackMove = false;
            u.patrol = false;
          }
        }
        break;
      }
      case 'scatter': {
        const list = ownedUnits(cmd.unitIds);
        if (!list.length) return;
        const cx = list.reduce((a, u) => a + u.x, 0) / list.length;
        const cy = list.reduce((a, u) => a + u.y, 0) / list.length;
        list.forEach((u, i) => {
          let dx = u.x - cx;
          let dy = u.y - cy;
          const d = Math.hypot(dx, dy);
          if (d < 6) {
            const ang = (i * Math.PI * 2) / list.length;
            dx = Math.cos(ang);
            dy = Math.sin(ang);
          } else {
            dx /= d;
            dy /= d;
          }
          u.tx = Math.max(28, Math.min(WORLD_WIDTH - 28, u.x + dx * 115));
          u.ty = Math.max(28, Math.min(WORLD_HEIGHT - 28, u.y + dy * 115));
          u.attackMove = false;
          u.patrol = false;
          u.hold = false;
          u.forcedUnitId = null;
          u.forcedBldId = null;
        });
        break;
      }
      case 'retreat': {
        const list = ownedUnits(cmd.unitIds);
        const cc = this.buildings.find((b) => b.ownerId === p.id && b.type === 'CommandCenter');
        list.forEach((u, i) => {
          if (cmd.woundedOnly && u.hp >= u.maxHp * 0.5) return;
          const pref: BuildingType = u.type === 'Infantry' ? 'Barracks' : u.type === 'Worker' ? 'CommandCenter' : 'WarFactory';
          let dest = this.buildings.find((b) => b.ownerId === p.id && b.type === pref) ?? cc;
          if (!dest) return;
          u.tx = Math.max(28, Math.min(WORLD_WIDTH - 28, dest.x + dest.w + 30 + ((i % 3) - 1) * 26));
          u.ty = Math.max(28, Math.min(WORLD_HEIGHT - 28, dest.y + dest.h * 0.5 + Math.floor(i / 3) * 26));
          u.attackMove = false;
          u.patrol = false;
          u.hold = false;
          u.forcedUnitId = null;
          u.forcedBldId = null;
        });
        break;
      }
      case 'formation': {
        if (cmd.formation) {
          p.formation = cmd.formation;
        } else {
          p.formation = p.formation === 'Line' ? 'Wedge' : p.formation === 'Wedge' ? 'Dispersed' : 'Line';
        }
        break;
      }
      case 'train': {
        const b = this.buildings.find((x) => x.id === cmd.bldId && x.ownerId === playerId);
        if (!b) return;
        const can =
          (b.type === 'CommandCenter' && cmd.unitType === 'Worker') ||
          (b.type === 'Barracks' && (cmd.unitType === 'Infantry' || cmd.unitType === 'Worker')) ||
          (b.type === 'WarFactory' && getWarFactoryRoster(p.faction).includes(cmd.unitType));
        if (!can) return;
        const count = cmd.batch ? 5 : 1;
        const s = getUnitStats(cmd.unitType, p.faction);
        for (let k = 0; k < count; k++) {
          if (b.queue.length >= 8 || p.money < s.cost) break;
          p.money -= s.cost;
          b.queue.push({ unitType: cmd.unitType, progress: 0, buildTime: s.buildTime, cost: s.cost });
        }
        break;
      }
      case 'build': {
        const s = getBuildingStats(cmd.bldType);
        if (p.money < s.cost) return;
        const tlx = cmd.x - s.width * 0.5;
        const tly = cmd.y - s.height * 0.5;
        if (tlx < 16 || tly < 16 || tlx + s.width > WORLD_WIDTH - 16 || tly + s.height > WORLD_HEIGHT - 16) return;
        if (overlapsObstacle(this.mapId, tlx, tly, s.width, s.height, 6)) return;
        const hitBld = this.buildings.some(
          (b) => tlx - 8 < b.x + b.w && tlx + s.width + 8 > b.x && tly - 8 < b.y + b.h && tly + s.height + 8 > b.y
        );
        if (hitBld) return;
        p.money -= s.cost;
        this.addBuilding(p, cmd.bldType, tlx, tly);
        this.recalcPower();
        break;
      }
      case 'rally': {
        const b = this.buildings.find((x) => x.id === cmd.bldId && x.ownerId === playerId);
        if (!b) return;
        b.hasRally = true;
        b.rallyX = Math.max(24, Math.min(WORLD_WIDTH - 24, cmd.x));
        b.rallyY = Math.max(24, Math.min(WORLD_HEIGHT - 24, cmd.y));
        break;
      }
      case 'repair_bld': {
        const b = this.buildings.find((x) => x.id === cmd.bldId && x.ownerId === playerId);
        if (b && b.hp < b.maxHp) b.repairing = !b.repairing;
        break;
      }
      case 'sell_bld': {
        const idx = this.buildings.findIndex((x) => x.id === cmd.bldId && x.ownerId === playerId);
        if (idx < 0) return;
        const b = this.buildings[idx];
        const s = getBuildingStats(b.type);
        const refund = Math.round(s.cost * 0.5 * Math.max(0.25, b.hp / b.maxHp));
        p.money += refund;
        this.frameEvents.push({ kind: 'Popup', x: b.x + b.w * 0.5, y: b.y, text: `+$${refund}`, color: '#f6c945' });
        this.buildings.splice(idx, 1);
        this.recalcPower();
        break;
      }
      case 'upgrade': {
        if (cmd.kind === 'armor' && !p.armorUpgraded && p.money >= ARMOR_UPGRADE_COST) {
          p.money -= ARMOR_UPGRADE_COST;
          p.armorUpgraded = true;
          for (const u of this.units) {
            if (u.ownerId === p.id) { const d = u.maxHp * 0.25; u.maxHp += d; u.hp += d; }
          }
        } else if (cmd.kind === 'weapon' && !p.weaponUpgraded && p.money >= WEAPON_UPGRADE_COST) {
          p.money -= WEAPON_UPGRADE_COST;
          p.weaponUpgraded = true;
          for (const u of this.units) {
            if (u.ownerId === p.id && u.dmg > 0) { u.baseDmg *= 1.25; u.dmg *= 1.25; }
          }
        } else if (cmd.kind === 'supply' && !p.supplyUpgraded && p.money >= SUPPLY_UPGRADE_COST) {
          p.money -= SUPPLY_UPGRADE_COST;
          p.supplyUpgraded = true;
          for (const u of this.units) {
            if (u.ownerId === p.id && u.type === 'Worker') u.speed *= 1.25;
          }
        }
        break;
      }
      case 'power': {
        const cx = Math.max(40, Math.min(WORLD_WIDTH - 40, cmd.x));
        const cy = Math.max(40, Math.min(WORLD_HEIGHT - 40, cmd.y));
        if (cmd.kind === 'SpySatellite' && p.spyCd <= 0) {
          p.spyCd = 30;
          this.activePowers.push({ ownerId: p.id, faction: p.faction, team: p.team, kind: 'SpySatellite', x: cx, y: cy, radius: 390, timer: 15, maxTimer: 15, tickTimer: 99 });
          this.frameEvents.push({ kind: 'Spy', x: cx, y: cy, r: 390 });
        } else if (cmd.kind === 'EmergencyRepair' && p.repairCd <= 0) {
          p.repairCd = 45;
          const r = 210;
          for (const u of this.units) {
            if (u.team === p.team && Math.hypot(u.x - cx, u.y - cy) <= r) {
              u.hp = Math.min(u.maxHp, u.hp + u.maxHp * 0.65);
            }
          }
          for (const b of this.buildings) {
            if (b.team === p.team && Math.hypot(b.x + b.w * 0.5 - cx, b.y + b.h * 0.5 - cy) <= r) {
              b.hp = Math.min(b.maxHp, b.hp + b.maxHp * 0.35);
            }
          }
          this.activePowers.push({ ownerId: p.id, faction: p.faction, team: p.team, kind: 'EmergencyRepair', x: cx, y: cy, radius: r, timer: 1.6, maxTimer: 1.6, tickTimer: 99 });
          this.frameEvents.push({ kind: 'Repair', x: cx, y: cy, r });
          this.frameEvents.push({ kind: 'Popup', x: cx, y: cy - 16, text: '+REPAIRED!', color: '#3bf07a' });
        } else if (cmd.kind === 'FactionStrike' && p.strikeCd <= 0) {
          p.strikeCd = 60;
          const dur = p.faction === 'USA' ? 4.0 : p.faction === 'China' ? 2.5 : 1.8;
          this.activePowers.push({ ownerId: p.id, faction: p.faction, team: p.team, kind: 'FactionStrike', x: cx, y: cy, radius: 110, timer: dur, maxTimer: dur, tickTimer: 0.05 });
          if (p.faction === 'GLA') {
            for (const [ox, oy] of [[-26, -20], [26, -20], [-26, 20], [26, 20]]) {
              const reb = this.addUnit(p, 'Infantry', cx + ox, cy + oy);
              this.promoteUnit(reb, 2);
            }
          }
          this.frameEvents.push({ kind: 'Strike', x: cx, y: cy, r: 110, faction: p.faction });
        }
        break;
      }
      case 'surrender': {
        // Destroy all structures of surrendering commander & trigger clean victory check
        for (let bi = this.buildings.length - 1; bi >= 0; bi--) {
          if (this.buildings[bi].ownerId === p.id) {
            const b = this.buildings[bi];
            this.frameEvents.push({ kind: 'Explosion', x: b.x + b.w * 0.5, y: b.y + b.h * 0.5, r: 46 });
            this.buildings.splice(bi, 1);
          }
        }
        p.alive = false;
        this.recalcPower();
        this.checkVictory();
        break;
      }
    }
  }

  step(dt: number): void {
    this.frameEvents = [];
    if (this.winnerTeam !== null) return;
    this.tick++;
    this.matchTime += dt;

    // 1. Recharge powers & update active superweapon strikes
    for (const p of this.players.values()) {
      const rate = p.rank >= 2 ? 1.25 : 1.0;
      if (p.spyCd > 0) p.spyCd = Math.max(0, p.spyCd - dt * rate);
      if (p.repairCd > 0) p.repairCd = Math.max(0, p.repairCd - dt * rate);
      if (p.strikeCd > 0) p.strikeCd = Math.max(0, p.strikeCd - dt * rate);
    }
    this.stepActivePowers(dt);

    // 2. Building production, active repairs & War Factory / Barracks support healing
    this.stepBuildings(dt);

    // 3. Unit movement, doctrines, workers & separation
    this.stepUnits(dt);

    // 4. Combat, turrets & projectiles
    this.stepCombat(dt);

    // 5. Oil Derricks & Battlefield Crates
    this.stepOilAndCrates(dt);

    // 6. Server-side AI controllers
    this.stepAI(dt);

    // 7. Victory check (every 10 ticks)
    if (this.tick % 10 === 0) this.checkVictory();
  }

  private recalcPower(): void {
    for (const p of this.players.values()) {
      let net = 0;
      for (const b of this.buildings) {
        if (b.ownerId === p.id) net += getBuildingStats(b.type).power;
      }
      p.powerNet = net;
    }
  }

  private stepActivePowers(dt: number): void {
    for (let i = this.activePowers.length - 1; i >= 0; i--) {
      const ap = this.activePowers[i];
      ap.timer -= dt;
      if (ap.timer <= 0) {
        this.activePowers.splice(i, 1);
        continue;
      }
      if (ap.kind !== 'FactionStrike') continue;
      ap.tickTimer -= dt;
      if (ap.tickTimer > 0) continue;

      const prog = 1 - ap.timer / ap.maxTimer;
      let ex = ap.x;
      let ey = ap.y;
      let dmg = 110;
      if (ap.faction === 'USA') {
        ap.tickTimer = 0.25;
        ex = ap.x + Math.cos(prog * Math.PI * 2) * 32;
        ey = ap.y + Math.sin(prog * Math.PI * 2) * 24;
        dmg = 52;
      } else if (ap.faction === 'China') {
        ap.tickTimer = 0.5;
        const ang = Math.floor(prog * 5) * 1.5;
        ex = ap.x + Math.cos(ang) * 48;
        ey = ap.y + Math.sin(ang) * 48;
        dmg = 140;
      } else {
        ap.tickTimer = 0.55;
        const ang = Math.floor(prog * 4) * 2.1;
        ex = ap.x + Math.cos(ang) * 46;
        ey = ap.y + Math.sin(ang) * 46;
        dmg = 115;
      }
      this.frameEvents.push({ kind: 'Explosion', x: ex, y: ey, r: 58, faction: ap.faction });
      const owner = this.players.get(ap.ownerId);
      for (let ui = this.units.length - 1; ui >= 0; ui--) {
        const u = this.units[ui];
        if (u.team === ap.team) continue;
        const d = Math.hypot(u.x - ex, u.y - ey);
        if (d <= 95) {
          u.hp -= dmg * (1 - (d / 95) * 0.45);
          u.hitFlash = 0.14;
          if (u.hp <= 0) {
            this.onUnitKilled(u, owner, null);
            this.units.splice(ui, 1);
          }
        }
      }
      for (let bi = this.buildings.length - 1; bi >= 0; bi--) {
        const b = this.buildings[bi];
        if (b.team === ap.team) continue;
        const d = Math.hypot(b.x + b.w * 0.5 - ex, b.y + b.h * 0.5 - ey);
        if (d <= 105) {
          b.hp -= dmg * 1.1;
          b.hitFlash = 0.14;
          if (b.hp <= 0) {
            this.onBuildingDestroyed(b, owner);
            this.buildings.splice(bi, 1);
            this.recalcPower();
          }
        }
      }
    }
  }

  private stepBuildings(dt: number): void {
    for (const b of this.buildings) {
      if (b.hitFlash > 0) b.hitFlash = Math.max(0, b.hitFlash - dt);
      if (b.attackTimer > 0) b.attackTimer = Math.max(0, b.attackTimer - dt);
      const p = this.players.get(b.ownerId);
      if (!p) continue;

      // Active paid building repair
      if (b.repairing && b.hp < b.maxHp) {
        const heal = 48 * dt;
        const cost = Math.max(1, Math.round(heal * 0.35));
        if (p.money >= cost) {
          p.money -= cost;
          b.hp = Math.min(b.maxHp, b.hp + heal);
          if (b.hp >= b.maxHp) b.repairing = false;
        } else {
          b.repairing = false;
        }
      }

      // Parallel per-building training queue
      if (b.queue.length > 0) {
        const lowPwr = p.faction !== 'GLA' && p.powerNet < 0;
        const speedMult = (lowPwr ? 0.5 : 1.0) * (p.rank >= 4 ? 1.25 : 1.0);
        const item = b.queue[0];
        item.progress += (dt * speedMult) / item.buildTime;
        if (item.progress >= 1.0) {
          b.queue.shift();
          const sx = b.x + b.w + 26 < WORLD_WIDTH - 24 ? b.x + b.w + 26 : b.x - 26;
          const sy = b.y + b.h * 0.5;
          if (this.units.length < 180) {
            const nu = this.addUnit(p, item.unitType, sx, sy);
            if (b.hasRally && item.unitType !== 'Worker') {
              nu.tx = b.rallyX;
              nu.ty = b.rallyY;
              nu.attackMove = true;
              nu.amx = b.rallyX;
              nu.amy = b.rallyY;
            }
          } else {
            p.money += item.cost;
          }
        }
      }

      // War Factory / Barracks / CC auto-support repair aura
      if (b.type === 'WarFactory' || b.type === 'Barracks' || b.type === 'CommandCenter') {
        const cx = b.x + b.w * 0.5;
        const cy = b.y + b.h * 0.5;
        for (const u of this.units) {
          if (u.team !== b.team || u.hp >= u.maxHp) continue;
          const isInf = u.type === 'Infantry' || u.type === 'Worker';
          if (b.type === 'CommandCenter' && u.type !== 'Worker') continue;
          if (b.type === 'Barracks' && !isInf) continue;
          if (b.type === 'WarFactory' && isInf) continue;
          if (Math.hypot(u.x - cx, u.y - cy) <= 135) {
            u.hp = Math.min(u.maxHp, u.hp + (b.type === 'WarFactory' ? 24 : 16) * dt);
          }
        }
      }
    }
  }

  private stepUnits(dt: number): void {
    const obstacles = getMapObstacles(this.mapId);
    for (const u of this.units) {
      if (u.attackTimer > 0) u.attackTimer = Math.max(0, u.attackTimer - dt);
      if (u.pdlTimer > 0) u.pdlTimer = Math.max(0, u.pdlTimer - dt);
      if (u.recoil > 0) u.recoil = Math.max(0, u.recoil - dt * 5.5);
      if (u.hitFlash > 0) u.hitFlash = Math.max(0, u.hitFlash - dt);
      u.combatIdle = Math.min(10, u.combatIdle + dt);

      // USA Battle Repair Drone & Heroic/Elite self-heal
      if (u.faction === 'USA' && u.combatIdle >= 3 && u.hp < u.maxHp && (u.type === 'Humvee' || u.type === 'Crusader' || u.type === 'Paladin')) {
        u.hp = Math.min(u.maxHp, u.hp + 4.5 * dt);
      }
      if (u.vet >= 2 && u.hp < u.maxHp) {
        u.hp = Math.min(u.maxHp, u.hp + (u.vet >= 3 ? 8 : 3) * dt);
      }

      // Movement (with Twin Rivers bridge steering so ground units smoothly cross via the 3 bridges!)
      let moveTx = u.tx;
      let moveTy = u.ty;
      if (this.mapId === 'rivers' && !u.isAircraft) {
        const riverX = 950;
        const crossing = (u.x < 915 && u.tx > 985) || (u.x > 985 && u.tx < 915);
        if (crossing) {
          const bridgesY = [290, 685, 1070];
          let bestBY = bridgesY[1];
          let bestBD = 1e9;
          for (const by of bridgesY) {
            const d = Math.abs(u.y - by) + Math.abs(u.ty - by) * 0.45;
            if (d < bestBD) { bestBD = d; bestBY = by; }
          }
          if (Math.abs(u.y - bestBY) > 26) {
            moveTx = u.x < riverX ? 885 : 1015;
            moveTy = bestBY;
          } else {
            moveTx = u.x < riverX ? 1020 : 880;
            moveTy = bestBY;
          }
        }
      }
      const dx = moveTx - u.x;
      const dy = moveTy - u.y;
      const dist = Math.hypot(dx, dy);
      if (dist > 2.5) {
        u.angle = Math.atan2(dy, dx);
        const armored = u.type !== 'Infantry' && u.type !== 'Worker' && !u.isAircraft;
        const dmgMult = armored && u.hp < u.maxHp * 0.35 ? 0.85 : 1.0;
        const step = u.speed * dmgMult * dt;
        if (step >= dist) {
          u.x = moveTx;
          u.y = moveTy;
        } else {
          u.x += (dx / dist) * step;
          u.y += (dy / dist) * step;
        }
      } else if (u.patrol) {
        const destX = u.patrolToB ? u.pbx : u.pax;
        const destY = u.patrolToB ? u.pby : u.pay;
        if (Math.hypot(destX - u.x, destY - u.y) < 30) {
          u.patrolToB = !u.patrolToB;
          u.tx = u.patrolToB ? u.pbx : u.pax;
          u.ty = u.patrolToB ? u.pby : u.pay;
          u.amx = u.tx;
          u.amy = u.ty;
          u.attackMove = true;
        }
      } else if (u.attackMove && Math.hypot(u.amx - u.x, u.amy - u.y) < 28) {
        u.attackMove = false;
      }

      // Ground obstacle & building push-out
      if (!u.isAircraft) {
        const r = u.size * 0.48;
        for (const o of obstacles) {
          const cx = Math.max(o.x, Math.min(u.x, o.x + o.w));
          const cy = Math.max(o.y, Math.min(u.y, o.y + o.h));
          const ox = u.x - cx;
          const oy = u.y - cy;
          const d = Math.hypot(ox, oy);
          if (d < r) {
            if (d > 0.01) {
              u.x += (ox / d) * (r - d);
              u.y += (oy / d) * (r - d);
            } else {
              u.y = o.y - r;
            }
          }
        }
      }
      u.x = Math.max(20, Math.min(WORLD_WIDTH - 20, u.x));
      u.y = Math.max(20, Math.min(WORLD_HEIGHT - 20, u.y));

      // Worker harvesting loop
      if (u.type === 'Worker') this.stepWorker(u, dt);
    }

    // Soft unit separation
    for (let i = 0; i < this.units.length; i++) {
      const a = this.units[i];
      for (let j = i + 1; j < this.units.length; j++) {
        const b = this.units[j];
        if (a.isAircraft !== b.isAircraft) continue;
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const minD = (a.size + b.size) * 0.45;
        const d2 = dx * dx + dy * dy;
        if (d2 > 0.01 && d2 < minD * minD) {
          const d = Math.sqrt(d2);
          const push = (minD - d) * 0.25;
          const nx = dx / d;
          const ny = dy / d;
          a.x -= nx * push;
          a.y -= ny * push;
          b.x += nx * push;
          b.y += ny * push;
        }
      }
    }
  }

  private stepWorker(u: SimUnit, dt: number): void {
    const p = this.players.get(u.ownerId);
    if (!p) return;
    const maxCarry = p.supplyUpgraded ? 420 : 300;
    const hTime = p.supplyUpgraded ? 2.2 : 3.0;
    const idle = Math.hypot(u.tx - u.x, u.ty - u.y) < 12;

    if (u.wState === 'Idle') {
      if (!idle) return;
      let best: SimSupplyPile | null = null;
      let bd = 1e9;
      for (const sp of this.piles) {
        if (sp.amount <= 0) continue;
        const d = Math.hypot(sp.x - u.x, sp.y - u.y);
        if (d < bd) { bd = d; best = sp; }
      }
      if (best) {
        u.wPileId = best.id;
        u.wState = 'ToSupply';
        u.tx = best.x;
        u.ty = best.y;
      }
    } else if (u.wState === 'ToSupply') {
      const pile = this.piles.find((sp) => sp.id === u.wPileId && sp.amount > 0);
      if (!pile) { u.wState = 'Idle'; return; }
      if (Math.hypot(pile.x - u.x, pile.y - u.y) < 48) {
        u.wState = 'Harvesting';
        u.wTimer = hTime;
        u.tx = u.x;
        u.ty = u.y;
      } else if (idle) {
        u.tx = pile.x;
        u.ty = pile.y;
      }
    } else if (u.wState === 'Harvesting') {
      u.wTimer -= dt;
      if (u.wTimer <= 0) {
        const pile = this.piles.find((sp) => sp.id === u.wPileId && sp.amount > 0);
        if (!pile) { u.wState = 'Idle'; return; }
        const got = Math.min(maxCarry, pile.amount);
        pile.amount -= got;
        u.wCarry = got;
        u.wState = 'Returning';
      }
    } else if (u.wState === 'Returning') {
      const drop =
        this.buildings.find((b) => b.ownerId === p.id && b.type === 'SupplyCenter') ??
        this.buildings.find((b) => b.ownerId === p.id && b.type === 'CommandCenter');
      if (!drop) { u.wState = 'Idle'; return; }
      const cx = drop.x + drop.w * 0.5;
      const cy = drop.y + drop.h * 0.5;
      if (Math.hypot(cx - u.x, cy - u.y) < 76) {
        p.money += u.wCarry;
        p.earned += u.wCarry;
        this.frameEvents.push({ kind: 'Popup', x: cx, y: drop.y - 6, text: `+$${u.wCarry}`, color: '#f6c945' });
        u.wCarry = 0;
        u.wState = 'ToSupply';
      } else {
        u.tx = cx;
        u.ty = cy;
      }
    }
  }

  private stepCombat(dt: number): void {
    // Signature Faction Doctrines: China Horde Bonus, Overlord Aura, Paladin PDL
    for (const u of this.units) {
      u.horde = false;
      if (u.faction === 'China' && u.type !== 'Worker') {
        let near = 0;
        for (const o of this.units) {
          if (o.ownerId === u.ownerId && o.type !== 'Worker' && Math.hypot(o.x - u.x, o.y - u.y) <= 120) {
            near++;
            if (near >= 4) { u.horde = true; break; }
          }
        }
      }
      if (u.type === 'Overlord') {
        for (const ally of this.units) {
          if (ally.id !== u.id && ally.team === u.team && ally.hp < ally.maxHp && Math.hypot(ally.x - u.x, ally.y - u.y) <= 135) {
            ally.hp = Math.min(ally.maxHp, ally.hp + 6 * dt);
          }
        }
      } else if (u.type === 'Paladin' && u.pdlTimer <= 0) {
        const pi = this.projectiles.findIndex((pr) => pr.team !== u.team && pr.kind === 'Rocket' && Math.hypot(pr.x - u.x, pr.y - u.y) <= 115);
        if (pi >= 0) {
          const pr = this.projectiles[pi];
          this.frameEvents.push({ kind: 'Laser', x: u.x, y: u.y, x2: pr.x, y2: pr.y });
          this.projectiles.splice(pi, 1);
          u.pdlTimer = 1.8;
        }
      }
    }

    // Unit targeting & firing
    for (const u of this.units) {
      if (u.dmg <= 0) continue;

      if (u.forcedUnitId !== null) {
        const t = this.units.find((x) => x.id === u.forcedUnitId && x.team !== u.team);
        if (!t) { u.forcedUnitId = null; }
        else {
          const d = Math.hypot(t.x - u.x, t.y - u.y);
          if (d <= u.range) {
            u.tx = u.x; u.ty = u.y;
            u.angle = Math.atan2(t.y - u.y, t.x - u.x);
            if (u.attackTimer <= 0) this.fireAtUnit(u, t);
          } else {
            u.tx = t.x; u.ty = t.y;
          }
          continue;
        }
      }
      if (u.forcedBldId !== null) {
        const b = this.buildings.find((x) => x.id === u.forcedBldId && x.team !== u.team);
        if (!b) { u.forcedBldId = null; }
        else {
          const bx = b.x + b.w * 0.5;
          const by = b.y + b.h * 0.5;
          const d = Math.hypot(bx - u.x, by - u.y) - Math.max(b.w, b.h) * 0.4;
          if (d <= u.range) {
            u.tx = u.x; u.ty = u.y;
            u.angle = Math.atan2(by - u.y, bx - u.x);
            if (u.attackTimer <= 0) this.fireAtBuilding(u, b);
          } else {
            u.tx = bx; u.ty = by;
          }
          continue;
        }
      }

      // Auto-acquire enemy unit (prioritize armed combat units over workers)
      let bestU: SimUnit | null = null;
      let bestD = u.range;
      let bestArmed = false;
      for (const o of this.units) {
        if (o.team === u.team) continue;
        const d = Math.hypot(o.x - u.x, o.y - u.y);
        if (d > u.range) continue;
        const armed = o.dmg > 0;
        if (!bestU || (armed && !bestArmed) || (armed === bestArmed && d < bestD)) {
          bestU = o; bestD = d; bestArmed = armed;
        }
      }
      if (bestU) {
        if (u.attackMove) { u.tx = u.x; u.ty = u.y; }
        u.angle = Math.atan2(bestU.y - u.y, bestU.x - u.x);
        if (u.attackTimer <= 0) this.fireAtUnit(u, bestU);
        continue;
      }

      // Auto-acquire enemy building (prioritize DefenseTurrets)
      let bestB: SimBuilding | null = null;
      let bestBD = u.range;
      let bestTurret = false;
      for (const b of this.buildings) {
        if (b.team === u.team) continue;
        const d = Math.hypot(b.x + b.w * 0.5 - u.x, b.y + b.h * 0.5 - u.y) - Math.max(b.w, b.h) * 0.35;
        if (d > u.range) continue;
        const isT = b.type === 'DefenseTurret';
        if (!bestB || (isT && !bestTurret) || (isT === bestTurret && d < bestBD)) {
          bestB = b; bestBD = d; bestTurret = isT;
        }
      }
      if (bestB) {
        if (u.attackMove) { u.tx = u.x; u.ty = u.y; }
        u.angle = Math.atan2(bestB.y + bestB.h * 0.5 - u.y, bestB.x + bestB.w * 0.5 - u.x);
        if (u.attackTimer <= 0) this.fireAtBuilding(u, bestB);
        continue;
      }

      if (u.attackMove) {
        u.tx = u.amx;
        u.ty = u.amy;
      }
    }

    // Defense Turrets
    for (const b of this.buildings) {
      if (b.type !== 'DefenseTurret' || b.attackTimer > 0) continue;
      const owner = this.players.get(b.ownerId);
      if (!owner) continue;
      if (owner.faction !== 'GLA' && owner.powerNet < 0) continue;
      const cx = b.x + b.w * 0.5;
      const cy = b.y + b.h * 0.5;
      let best: SimUnit | null = null;
      let bd = 250;
      for (const o of this.units) {
        if (o.team === b.team) continue;
        const d = Math.hypot(o.x - cx, o.y - cy);
        if (d < bd) { bd = d; best = o; }
      }
      if (best) {
        b.turretAngle = Math.atan2(best.y - cy, best.x - cx);
        b.attackTimer = b.faction === 'China' ? 0.35 : b.faction === 'USA' ? 0.85 : 0.75;
        const kind = b.faction === 'China' ? 'Bullet' : 'Rocket';
        this.projectiles.push({
          id: this.nextId++,
          ownerId: b.ownerId,
          team: b.team,
          faction: b.faction,
          kind,
          x: cx,
          y: cy,
          px: cx,
          py: cy,
          tx: best.x,
          ty: best.y,
          speed: 460,
          dmg: b.faction === 'China' ? 15 : b.faction === 'USA' ? 32 : 26,
          splash: kind === 'Rocket' ? 16 : 0,
          attackerUnitId: null,
          targetUnitId: best.id,
          targetBldId: null,
          flank: false,
          life: 1.5,
        });
      }
    }

    // Update projectiles & resolve impacts
    for (let i = this.projectiles.length - 1; i >= 0; i--) {
      const pr = this.projectiles[i];
      pr.life -= dt;
      if (pr.life <= 0) { this.projectiles.splice(i, 1); continue; }
      if (pr.targetUnitId !== null) {
        const tu = this.units.find((x) => x.id === pr.targetUnitId);
        if (tu) { pr.tx = tu.x; pr.ty = tu.y; }
      }
      pr.px = pr.x;
      pr.py = pr.y;
      const dx = pr.tx - pr.x;
      const dy = pr.ty - pr.y;
      const d = Math.hypot(dx, dy);
      const step = pr.speed * dt;
      if (d <= step + 6) {
        pr.x = pr.tx;
        pr.y = pr.ty;
        this.resolveProjectileImpact(pr);
        this.projectiles.splice(i, 1);
      } else {
        pr.x += (dx / d) * step;
        pr.y += (dy / d) * step;
      }
    }
  }

  private fireAtUnit(u: SimUnit, t: SimUnit): void {
    const vetMult = u.vet >= 3 ? 0.78 : u.vet >= 1 ? 0.90 : 1.0;
    const hordeMult = u.horde ? 0.82 : 1.0;
    u.attackTimer = u.cooldown * vetMult * hordeMult;
    u.recoil = 1.0;
    u.combatIdle = 0;
    const s = getUnitStats(u.type, u.faction);
    const mult = getDamageMultiplier(u.type, t.type);
    const armorMult = getDirectionalArmorMultiplier(u.x, u.y, t);
    const speed = s.projectile === 'Laser' ? 920 : s.projectile === 'Bullet' ? 640 : s.projectile === 'Shell' ? 430 : 380;
    const mx = u.x + Math.cos(u.angle) * (u.size * 0.5);
    const my = u.y + Math.sin(u.angle) * (u.size * 0.5);
    this.projectiles.push({
      id: this.nextId++,
      ownerId: u.ownerId,
      team: u.team,
      faction: u.faction,
      kind: s.projectile,
      x: mx,
      y: my,
      px: mx,
      py: my,
      tx: t.x,
      ty: t.y,
      speed,
      dmg: u.dmg * mult * armorMult,
      splash: s.splash,
      attackerUnitId: u.id,
      targetUnitId: t.id,
      targetBldId: null,
      flank: armorMult > 1.05,
      life: 2.0,
    });
  }

  private fireAtBuilding(u: SimUnit, b: SimBuilding): void {
    const vetMult = u.vet >= 3 ? 0.78 : u.vet >= 1 ? 0.90 : 1.0;
    const hordeMult = u.horde ? 0.82 : 1.0;
    u.attackTimer = u.cooldown * vetMult * hordeMult;
    u.recoil = 1.0;
    u.combatIdle = 0;
    const s = getUnitStats(u.type, u.faction);
    const bMult = u.type === 'Overlord' || u.type === 'Paladin' ? 1.45 : u.type === 'Infantry' ? 0.85 : 1.25;
    const speed = s.projectile === 'Laser' ? 920 : s.projectile === 'Bullet' ? 640 : s.projectile === 'Shell' ? 430 : 380;
    const mx = u.x + Math.cos(u.angle) * (u.size * 0.5);
    const my = u.y + Math.sin(u.angle) * (u.size * 0.5);
    this.projectiles.push({
      id: this.nextId++,
      ownerId: u.ownerId,
      team: u.team,
      faction: u.faction,
      kind: s.projectile,
      x: mx,
      y: my,
      px: mx,
      py: my,
      tx: b.x + b.w * 0.5,
      ty: b.y + b.h * 0.5,
      speed,
      dmg: u.dmg * bMult,
      splash: s.splash,
      attackerUnitId: u.id,
      targetUnitId: null,
      targetBldId: b.id,
      flank: false,
      life: 2.0,
    });
  }

  private resolveProjectileImpact(pr: SimProjectile): void {
    const owner = this.players.get(pr.ownerId);
    const attacker = pr.attackerUnitId !== null ? this.units.find((x) => x.id === pr.attackerUnitId) ?? null : null;

    if (pr.targetUnitId !== null) {
      const idx = this.units.findIndex((x) => x.id === pr.targetUnitId);
      if (idx >= 0) {
        const u = this.units[idx];
        u.hp -= pr.dmg;
        u.hitFlash = 0.13;
        u.combatIdle = 0;
        if (pr.flank) {
          if (owner) owner.flanks++;
          this.frameEvents.push({ kind: 'Flank', x: u.x, y: u.y });
          this.frameEvents.push({ kind: 'Popup', x: u.x, y: u.y - 16, text: 'FLANK!', color: '#ffb82e' });
        }
        if (u.hp <= 0) {
          this.onUnitKilled(u, owner, attacker);
          this.units.splice(idx, 1);
        }
      }
    } else if (pr.targetBldId !== null) {
      const idx = this.buildings.findIndex((x) => x.id === pr.targetBldId);
      if (idx >= 0) {
        const b = this.buildings[idx];
        b.hp -= pr.dmg;
        b.hitFlash = 0.13;
        if (b.hp <= 0) {
          this.onBuildingDestroyed(b, owner);
          this.buildings.splice(idx, 1);
          this.recalcPower();
        }
      }
    }

    if (pr.splash > 0) {
      for (let i = this.units.length - 1; i >= 0; i--) {
        const u = this.units[i];
        if (u.team === pr.team || u.id === pr.targetUnitId) continue;
        const d = Math.hypot(u.x - pr.x, u.y - pr.y);
        if (d <= pr.splash) {
          u.hp -= pr.dmg * 0.45 * (1 - (d / pr.splash) * 0.5);
          u.hitFlash = 0.12;
          if (u.hp <= 0) {
            this.onUnitKilled(u, owner, attacker);
            this.units.splice(i, 1);
          }
        }
      }
    }
  }

  private onUnitKilled(victim: SimUnit, killer: SimPlayer | undefined, attacker: SimUnit | null): void {
    this.frameEvents.push({ kind: 'Explosion', x: victim.x, y: victim.y, r: victim.size * 1.1 });
    const vp = this.players.get(victim.ownerId);
    if (vp) vp.losses++;
    if (killer) {
      killer.kills++;
      killer.strikeCd = Math.max(0, killer.strikeCd - 2.5);
      this.awardXp(killer, 15);
      if (killer.kills % 5 === 0 && this.crates.length < 8) {
        this.crates.push({ id: this.nextId++, x: victim.x, y: victim.y, kind: 'Salvage' });
      }
    }
    if (attacker) {
      if (this.promoteUnit(attacker, 1)) {
        this.frameEvents.push({ kind: 'Popup', x: attacker.x, y: attacker.y - 16, text: 'PROMOTED!', color: '#f6c945' });
      }
      if (attacker.faction === 'GLA' && victim.type !== 'Infantry' && victim.type !== 'Worker' && killer) {
        attacker.hp = Math.min(attacker.maxHp, attacker.hp + 15);
        killer.money += 45;
        killer.earned += 45;
        this.frameEvents.push({ kind: 'Popup', x: victim.x, y: victim.y - 14, text: '+$45 SCRAP', color: '#e5a623' });
      }
    }
  }

  private onBuildingDestroyed(b: SimBuilding, killer: SimPlayer | undefined): void {
    const cx = b.x + b.w * 0.5;
    const cy = b.y + b.h * 0.5;
    this.frameEvents.push({ kind: 'Explosion', x: cx, y: cy, r: Math.max(b.w, b.h) * 0.85 });
    if (killer) {
      killer.razed++;
      killer.strikeCd = Math.max(0, killer.strikeCd - 6.0);
      this.awardXp(killer, 40);
      if (this.crates.length < 8) {
        this.crates.push({ id: this.nextId++, x: cx, y: cy, kind: 'Cash' });
      }
    }
    // Signature GLA Rebel Hole ambush!
    if (b.faction === 'GLA' && (b.type === 'CommandCenter' || b.type === 'Barracks' || b.type === 'WarFactory')) {
      const owner = this.players.get(b.ownerId);
      if (owner) {
        this.addUnit(owner, 'Infantry', cx - 18, cy);
        this.addUnit(owner, 'Infantry', cx + 18, cy);
      }
    }
  }

  private stepOilAndCrates(dt: number): void {
    for (const d of this.derricks) {
      const ownersNear = new Set<string>();
      for (const u of this.units) {
        if (u.isAircraft) continue;
        if (Math.hypot(u.x - d.x, u.y - d.y) <= 95) ownersNear.add(u.ownerId);
      }
      if (ownersNear.size === 1) {
        const sole = [...ownersNear][0];
        if (d.ownerId !== sole) {
          if (d.capOwnerId !== sole) { d.capOwnerId = sole; d.capProgress = 0; }
          d.capProgress += dt / 3.0;
          if (d.capProgress >= 1.0) {
            const p = this.players.get(sole);
            if (p) {
              d.ownerId = sole;
              d.ownerFaction = p.faction;
              d.capOwnerId = null;
              d.capProgress = 0;
              d.incomeTimer = 0;
              p.money += 250;
              p.earned += 250;
              this.awardXp(p, 35);
              this.frameEvents.push({ kind: 'Popup', x: d.x, y: d.y - 24, text: 'OIL +$250', color: '#f6c945' });
            }
          }
        }
      } else if (ownersNear.size === 0 && d.capProgress > 0) {
        d.capProgress = Math.max(0, d.capProgress - dt * 0.25);
        if (d.capProgress === 0) d.capOwnerId = null;
      }
      if (d.ownerId) {
        d.incomeTimer += dt;
        if (d.incomeTimer >= 3.0) {
          d.incomeTimer -= 3.0;
          const p = this.players.get(d.ownerId);
          if (p) {
            p.money += 60;
            p.earned += 60;
            this.frameEvents.push({ kind: 'Popup', x: d.x, y: d.y - 18, text: '+$60 OIL', color: '#f6c945' });
          }
        }
      }
    }

    // Periodic crate spawns & pickups
    this.crateSpawnTimer -= dt;
    if (this.crateSpawnTimer <= 0) {
      this.crateSpawnTimer = 24;
      if (this.crates.length < 6) {
        const spots: Array<[number, number]> = [[820, 685], [1070, 740], [560, 540], [1120, 440], [780, 1020], [1240, 760]];
        const kinds: CrateKind[] = ['Cash', 'Repair', 'Salvage'];
        for (let k = 0; k < spots.length; k++) {
          const [sx, sy] = spots[(this.crateSeq + k) % spots.length];
          if (!overlapsObstacle(this.mapId, sx - 20, sy - 20, 40, 40, 6)) {
            this.crates.push({ id: this.nextId++, x: sx, y: sy, kind: kinds[this.crateSeq % kinds.length] });
            this.crateSeq++;
            break;
          }
        }
      }
    }

    for (let i = this.crates.length - 1; i >= 0; i--) {
      const c = this.crates[i];
      const picker = this.units.find((u) => !u.isAircraft && Math.hypot(u.x - c.x, u.y - c.y) <= 34);
      if (!picker) continue;
      const p = this.players.get(picker.ownerId);
      if (p) {
        if (c.kind === 'Cash') {
          p.money += 500; p.earned += 500;
          this.frameEvents.push({ kind: 'Popup', x: c.x, y: c.y - 12, text: '+$500 CRATE', color: '#f6c945' });
        } else if (c.kind === 'Repair') {
          for (const ally of this.units) {
            if (ally.team === p.team && Math.hypot(ally.x - c.x, ally.y - c.y) <= 160) ally.hp = ally.maxHp;
          }
          this.frameEvents.push({ kind: 'Popup', x: c.x, y: c.y - 12, text: 'REPAIRED!', color: '#3bf07a' });
        } else {
          this.promoteUnit(picker, 2);
          picker.hp = picker.maxHp;
          this.frameEvents.push({ kind: 'Popup', x: c.x, y: c.y - 12, text: 'SALVAGE UP!', color: '#e472ff' });
        }
        this.awardXp(p, 20);
      }
      this.crates.splice(i, 1);
    }
  }

  private stepAI(dt: number): void {
    const thinkInt = this.difficulty === 'Easy' ? 3.0 : this.difficulty === 'Normal' ? 2.0 : 1.25;
    const atkInt = this.difficulty === 'Easy' ? 68 : this.difficulty === 'Normal' ? 46 : 32;
    const maxArmy = this.difficulty === 'Easy' ? 6 : this.difficulty === 'Normal' ? 10 : 14;

    for (const p of this.players.values()) {
      if (!p.isAI || !p.alive) continue;
      p.aiThinkTimer += dt;
      p.aiAttackTimer += dt;
      p.aiIncomeTimer += dt;
      p.aiOilTimer -= dt;

      if (p.aiIncomeTimer >= 2.0) {
        p.aiIncomeTimer -= 2.0;
        p.money += this.difficulty === 'Easy' ? 70 : this.difficulty === 'Normal' ? 120 : 185;
      }

      if (p.aiThinkTimer >= thinkInt) {
        p.aiThinkTimer = 0;
        const myBlds = this.buildings.filter((b) => b.ownerId === p.id);
        const cc = myBlds.find((b) => b.type === 'CommandCenter');
        if (!cc) continue;
        const fac = myBlds.find((b) => b.type === 'WarFactory');
        const bks = myBlds.find((b) => b.type === 'Barracks');
        const myUnits = this.units.filter((u) => u.ownerId === p.id);
        const combatN = myUnits.filter((u) => u.type !== 'Worker').length;

        if (this.difficulty !== 'Easy' && fac) {
          if (!p.armorUpgraded && p.money >= ARMOR_UPGRADE_COST + 1100) this.applyCommand(p.id, { type: 'upgrade', kind: 'armor' });
          else if (!p.weaponUpgraded && p.money >= WEAPON_UPGRADE_COST + 1300) this.applyCommand(p.id, { type: 'upgrade', kind: 'weapon' });
        }

        if (combatN < maxArmy) {
          const slot = p.aiStep++ % 4;
          const roster = getWarFactoryRoster(p.faction).filter((t) => t !== 'Worker');
          if (slot === 0 && bks && bks.queue.length < 2) {
            this.applyCommand(p.id, { type: 'train', bldId: bks.id, unitType: 'Infantry' });
          } else if (fac && fac.queue.length < 2) {
            // Dynamic counter against enemy air
            const enemyAir = this.units.filter((u) => u.team !== p.team && u.isAircraft).length;
            let pick = roster[slot % roster.length];
            if (this.difficulty !== 'Easy' && enemyAir >= 2) {
              pick = p.faction === 'USA' ? 'Humvee' : 'QuadCannon';
            }
            this.applyCommand(p.id, { type: 'train', bldId: fac.id, unitType: pick });
          }
        }
      }

      if (p.aiOilTimer <= 0) {
        p.aiOilTimer = 22;
        const oil = this.derricks.find((d) => d.ownerId !== p.id);
        if (oil) {
          const idle = this.units.filter((u) => u.ownerId === p.id && u.type !== 'Worker' && !u.isAircraft && Math.hypot(u.tx - u.x, u.ty - u.y) < 12).slice(0, 2);
          if (idle.length) this.applyCommand(p.id, { type: 'move', unitIds: idle.map((u) => u.id), x: oil.x, y: oil.y, attackMove: true });
        }
      }

      if (p.aiAttackTimer >= atkInt) {
        p.aiAttackTimer = 0;
        p.aiWaves++;
        const enemyCC = this.buildings.find((b) => b.team !== p.team && b.type === 'CommandCenter') ?? this.buildings.find((b) => b.team !== p.team);
        if (enemyCC) {
          const army = this.units.filter((u) => u.ownerId === p.id && u.type !== 'Worker');
          const attackers = army.length >= 5 ? army.slice(2) : army;
          if (attackers.length) {
            this.applyCommand(p.id, { type: 'move', unitIds: attackers.map((u) => u.id), x: enemyCC.x + enemyCC.w * 0.5, y: enemyCC.y + enemyCC.h * 0.5, attackMove: true });
          }
        }
      }
    }
  }

  private checkVictory(): void {
    const aliveTeams = new Set<number>();
    for (const p of this.players.values()) {
      const hasCC = this.buildings.some((b) => b.ownerId === p.id && b.type === 'CommandCenter');
      p.alive = hasCC;
      if (hasCC) aliveTeams.add(p.team);
    }
    if (aliveTeams.size <= 1) {
      const wt = aliveTeams.size === 1 ? [...aliveTeams][0] : -1;
      this.winnerTeam = wt;
      const winners = [...this.players.values()].filter((p) => p.team === wt).map((p) => p.name);
      this.winnerName = winners.length ? winners.join(' & ') : 'Draw';
    }
  }

  getSnapshot() {
    return {
      tick: this.tick,
      time: Number(this.matchTime.toFixed(2)),
      mapId: this.mapId,
      difficulty: this.difficulty,
      mode: this.mode,
      winnerTeam: this.winnerTeam,
      winnerName: this.winnerName,
      players: [...this.players.values()].map((p) => ({
        id: p.id,
        name: p.name,
        faction: p.faction,
        team: p.team,
        isAI: p.isAI,
        money: Math.floor(p.money),
        powerNet: p.powerNet,
        armorUpgraded: p.armorUpgraded,
        weaponUpgraded: p.weaponUpgraded,
        supplyUpgraded: p.supplyUpgraded,
        xp: p.xp,
        rank: p.rank,
        kills: p.kills,
        losses: p.losses,
        flanks: p.flanks,
        razed: p.razed,
        earned: Math.floor(p.earned),
        spyCd: Number(p.spyCd.toFixed(1)),
        repairCd: Number(p.repairCd.toFixed(1)),
        strikeCd: Number(p.strikeCd.toFixed(1)),
        formation: p.formation,
        alive: p.alive,
      })),
      units: this.units.map((u) => ({
        id: u.id,
        o: u.ownerId,
        f: u.faction,
        tm: u.team,
        t: u.type,
        x: Math.round(u.x),
        y: Math.round(u.y),
        tx: Math.round(u.tx),
        ty: Math.round(u.ty),
        a: Number(u.angle.toFixed(2)),
        s: u.size,
        hp: Math.round(u.hp),
        mhp: Math.round(u.maxHp),
        rng: u.range,
        rec: Number(u.recoil.toFixed(2)),
        hf: Number(u.hitFlash.toFixed(2)),
        horde: u.horde ? 1 : 0,
        vet: u.vet,
        k: u.kills,
        hold: u.hold ? 1 : 0,
        ptl: u.patrol ? 1 : 0,
        pax: Math.round(u.pax),
        pay: Math.round(u.pay),
        pbx: Math.round(u.pbx),
        pby: Math.round(u.pby),
        air: u.isAircraft ? 1 : 0,
        wc: u.wCarry,
        ci: Number(u.combatIdle.toFixed(1)),
      })),
      buildings: this.buildings.map((b) => ({
        id: b.id,
        o: b.ownerId,
        f: b.faction,
        tm: b.team,
        t: b.type,
        x: Math.round(b.x),
        y: Math.round(b.y),
        w: b.w,
        h: b.h,
        hp: Math.round(b.hp),
        mhp: Math.round(b.maxHp),
        rep: b.repairing ? 1 : 0,
        hr: b.hasRally ? 1 : 0,
        rx: Math.round(b.rallyX),
        ry: Math.round(b.rallyY),
        ta: Number(b.turretAngle.toFixed(2)),
        hf: Number(b.hitFlash.toFixed(2)),
        q: b.queue.map((qi) => ({ t: qi.unitType, p: Number(qi.progress.toFixed(2)) })),
      })),
      projectiles: this.projectiles.map((pr) => ({
        k: pr.kind,
        x: Math.round(pr.x),
        y: Math.round(pr.y),
        px: Math.round(pr.px),
        py: Math.round(pr.py),
      })),
      piles: this.piles.map((sp) => ({ id: sp.id, x: sp.x, y: sp.y, amt: sp.amount, max: sp.maxAmount })),
      derricks: this.derricks.map((d) => ({
        id: d.id,
        x: d.x,
        y: d.y,
        of: d.ownerFaction,
        cp: Number(d.capProgress.toFixed(2)),
      })),
      crates: this.crates,
      powers: this.activePowers.map((ap) => ({
        k: ap.kind,
        f: ap.faction,
        x: Math.round(ap.x),
        y: Math.round(ap.y),
        r: ap.radius,
        p: Number((1 - ap.timer / ap.maxTimer).toFixed(2)),
      })),
      events: this.frameEvents,
    };
  }
}
