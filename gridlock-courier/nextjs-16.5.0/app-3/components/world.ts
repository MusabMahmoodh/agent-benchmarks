// Map dimensions shared by the engine, the 3D renderer and the minimap.
export const TILE = 32;
export const COLS = 64;
export const ROWS = 44;
export const WORLD_W = COLS * TILE; // 2048 map units
export const WORLD_H = ROWS * TILE; // 1408 map units
// the game canvas (the view onto the city)
export const VIEW_W = 960;
export const VIEW_H = 640;

// grid cell kinds
export const CELL_BLOCK = 0; // buildings, parks, sidewalks
export const CELL_ROAD = 1;
export const CELL_WATER = 2;
export const CELL_BRIDGE = 3;
export const CELL_BANK = 4; // riverside promenade (not drivable)

export const isDrivableCell = (v: number) => v === CELL_ROAD || v === CELL_BRIDGE;
