// Persistent SQLite Career Leaderboard & Match History Store (Home Runtime `bun:sqlite`)
import { Database } from 'bun:sqlite';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

export interface CommanderRecord {
  name: string;
  elo: number;
  wins: number;
  losses: number;
  kills: number;
  flanks: number;
  razed: number;
  favoriteFaction: string;
  bestWinSec: number;
}

export interface MatchRecord {
  id: number;
  roomCode: string;
  mapId: string;
  mode: string;
  difficulty: string;
  winnerName: string;
  durationSec: number;
  players: Array<{ name: string; faction: string; kills: number; losses: number; flanks: number; won: boolean }>;
  createdAt: number;
}

export class GeneralsStore {
  private db: Database;

  constructor(dbPath = ':memory:') {
    if (dbPath !== ':memory:') {
      mkdirSync(dirname(dbPath), { recursive: true });
    }
    this.db = new Database(dbPath);
    this.db.run(`
      CREATE TABLE IF NOT EXISTS commanders (
        name TEXT PRIMARY KEY,
        elo INTEGER NOT NULL DEFAULT 1200,
        wins INTEGER NOT NULL DEFAULT 0,
        losses INTEGER NOT NULL DEFAULT 0,
        kills INTEGER NOT NULL DEFAULT 0,
        flanks INTEGER NOT NULL DEFAULT 0,
        razed INTEGER NOT NULL DEFAULT 0,
        favorite_faction TEXT NOT NULL DEFAULT 'USA',
        best_win_sec INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
    `);
    this.db.run(`
      CREATE TABLE IF NOT EXISTS matches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        room_code TEXT NOT NULL,
        map_id TEXT NOT NULL,
        mode TEXT NOT NULL,
        difficulty TEXT NOT NULL,
        winner_name TEXT NOT NULL,
        duration_sec INTEGER NOT NULL,
        players_json TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);
  }

  recordMatch(input: {
    roomCode: string;
    mapId: string;
    mode: string;
    difficulty: string;
    winnerName: string;
    durationSec: number;
    players: Array<{ name: string; faction: string; isAI: boolean; kills: number; losses: number; flanks: number; razed: number; won: boolean }>;
  }): number {
    const now = Date.now();
    const compactPlayers = input.players.map((p) => ({
      name: p.name,
      faction: p.faction,
      kills: p.kills,
      losses: p.losses,
      flanks: p.flanks,
      won: p.won,
    }));

    this.db
      .query(
        'INSERT INTO matches (room_code, map_id, mode, difficulty, winner_name, duration_sec, players_json, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)'
      )
      .run(
        input.roomCode,
        input.mapId,
        input.mode,
        input.difficulty,
        input.winnerName,
        Math.round(input.durationSec),
        JSON.stringify(compactPlayers),
        now
      );

    // Update human commander stats & ELO ratings
    const getCmd = this.db.query('SELECT * FROM commanders WHERE name = ?');
    const upsert = this.db.query(`
      INSERT INTO commanders (name, elo, wins, losses, kills, flanks, razed, favorite_faction, best_win_sec, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(name) DO UPDATE SET
        elo = excluded.elo,
        wins = excluded.wins,
        losses = excluded.losses,
        kills = excluded.kills,
        flanks = excluded.flanks,
        razed = excluded.razed,
        favorite_faction = excluded.favorite_faction,
        best_win_sec = excluded.best_win_sec,
        updated_at = excluded.updated_at
    `);

    const kFactor = input.mode === 'pvp1v1' || input.mode === 'ffa3' ? 32 : 18;
    for (const p of input.players) {
      if (p.isAI) continue;
      const existing = getCmd.get(p.name) as any;
      const prevElo = existing ? Number(existing.elo) : 1200;
      const delta = p.won ? kFactor : -Math.round(kFactor * 0.65);
      const nextElo = Math.max(800, prevElo + delta);
      const wins = (existing ? Number(existing.wins) : 0) + (p.won ? 1 : 0);
      const losses = (existing ? Number(existing.losses) : 0) + (p.won ? 0 : 1);
      const kills = (existing ? Number(existing.kills) : 0) + p.kills;
      const flanks = (existing ? Number(existing.flanks) : 0) + p.flanks;
      const razed = (existing ? Number(existing.razed) : 0) + p.razed;
      const prevBest = existing ? Number(existing.best_win_sec) : 0;
      const dur = Math.max(1, Math.round(input.durationSec));
      const bestWin = p.won && (prevBest === 0 || dur < prevBest) ? dur : prevBest;

      upsert.run(p.name, nextElo, wins, losses, kills, flanks, razed, p.faction, bestWin, now);
    }

    const row = this.db.query('SELECT last_insert_rowid() AS id').get() as any;
    return Number(row?.id ?? 0);
  }

  getLeaderboard(limit = 12): CommanderRecord[] {
    const rows = this.db
      .query(
        'SELECT name, elo, wins, losses, kills, flanks, razed, favorite_faction, best_win_sec FROM commanders ORDER BY elo DESC, wins DESC, kills DESC LIMIT ?'
      )
      .all(limit) as any[];
    return rows.map((r) => ({
      name: String(r.name),
      elo: Number(r.elo),
      wins: Number(r.wins),
      losses: Number(r.losses),
      kills: Number(r.kills),
      flanks: Number(r.flanks),
      razed: Number(r.razed),
      favoriteFaction: String(r.favorite_faction),
      bestWinSec: Number(r.best_win_sec),
    }));
  }

  getRecentMatches(limit = 10): MatchRecord[] {
    const rows = this.db
      .query(
        'SELECT id, room_code, map_id, mode, difficulty, winner_name, duration_sec, players_json, created_at FROM matches ORDER BY id DESC LIMIT ?'
      )
      .all(limit) as any[];
    return rows.map((r) => ({
      id: Number(r.id),
      roomCode: String(r.room_code),
      mapId: String(r.map_id),
      mode: String(r.mode),
      difficulty: String(r.difficulty),
      winnerName: String(r.winner_name),
      durationSec: Number(r.duration_sec),
      players: JSON.parse(String(r.players_json || '[]')),
      createdAt: Number(r.created_at),
    }));
  }

  close(): void {
    this.db.close();
  }
}
