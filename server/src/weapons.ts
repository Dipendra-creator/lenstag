// The guns. Every number the referee checks lives here, and the server sends
// this table to the phones in each room state, so the app never has its own copy.

export type WeaponId = "viper" | "hornet" | "falcon" | "longbow";
export type Caliber = "9mm" | "5.56mm" | "7.62mm";

export interface Weapon {
  id: WeaponId;
  name: string;
  kind: "Pistol" | "SMG" | "Rifle" | "Sniper";
  caliber: Caliber;
  /** Shield taken by a body hit. */
  damage: number;
  /** Body damage is multiplied by this on a headshot. */
  headMultiplier: number;
  magSize: number;
  /** Shortest time between two shots. */
  fireGapMs: number;
  /** Hold to keep firing (true) or one tap per shot. */
  auto: boolean;
  reloadMs: number;
}

export const WEAPONS: Record<WeaponId, Weapon> = {
  viper: {
    id: "viper",
    name: "Viper P9",
    kind: "Pistol",
    caliber: "9mm",
    damage: 18,
    headMultiplier: 2,
    magSize: 12,
    fireGapMs: 220,
    auto: false,
    reloadMs: 1_400,
  },
  hornet: {
    id: "hornet",
    name: "Hornet SMG",
    kind: "SMG",
    caliber: "9mm",
    damage: 12,
    headMultiplier: 1.5,
    magSize: 30,
    fireGapMs: 90,
    auto: true,
    reloadMs: 1_900,
  },
  falcon: {
    id: "falcon",
    name: "Falcon AR",
    kind: "Rifle",
    caliber: "5.56mm",
    damage: 22,
    headMultiplier: 1.75,
    magSize: 30,
    fireGapMs: 130,
    auto: true,
    reloadMs: 2_300,
  },
  longbow: {
    id: "longbow",
    name: "Longbow",
    kind: "Sniper",
    caliber: "7.62mm",
    damage: 65,
    headMultiplier: 2,
    magSize: 5,
    fireGapMs: 1_300,
    auto: false,
    reloadMs: 3_000,
  },
};

export const WEAPON_ORDER: WeaponId[] = ["viper", "hornet", "falcon", "longbow"];

/** Spare rounds each player starts every life with, shared by guns of a calibre. */
export const START_RESERVE: Record<Caliber, number> = {
  "9mm": 90,
  "5.56mm": 90,
  "7.62mm": 15,
};

export function isWeaponId(x: unknown): x is WeaponId {
  return typeof x === "string" && Object.prototype.hasOwnProperty.call(WEAPONS, x);
}

/** Shield taken by one hit, rounded to a whole number. */
export function damageFor(weapon: Weapon, part: "body" | "head"): number {
  return Math.round(weapon.damage * (part === "head" ? weapon.headMultiplier : 1));
}
