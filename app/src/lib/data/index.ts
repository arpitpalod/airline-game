// Every read the app makes, as React Query hooks, by area. Keys: ['ref'] reference data, ['w', world, ...] world data,
// ['a', airline, ...] the player's own books. Actions invalidate ['a', id] and ['w', world].
export * from './core';
export * from './worlds';
export * from './airline';
export * from './market';
export * from './studies';
export * from './ops';
export * from './selling';
