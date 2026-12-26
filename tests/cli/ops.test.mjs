import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { cli, apply, sample, read, load, level, layer, field } from './helpers.mjs';

const PLAT = 'Typical_2D_platformer_example', VANIA = 'WorldMap_GridVania_layout', ENT = 'Entities', ALL = 'Test_file_for_API_showing_all_features';

async function ok(file, ops, ...flags) {
	const r = await apply(file, ops, ...flags);
	assert.equal(r.code, 0, r.stderr);
	return r.json;
}

/** Expect a failure that leaves the project untouched */
async function fails(file, ops, pattern) {
	const before = read(file);
	const r = await apply(file, ops);
	assert.notEqual(r.code, 0, 'should have failed');
	assert.equal(r.json?.ok, false, r.stderr);
	assert.match(r.json.error, pattern);
	assert.equal(read(file), before, 'project must be untouched');
}

const cave = { op: 'createLevel', id: 'Cave_1', x: 2000, y: 0, width: 256, height: 128 };

test('create, paint and populate a level', async t => {
	const file = sample(t, PLAT);
	const r = await ok(file, [
		cave,
		{ op: 'paintIntGrid', level: 'Cave_1', layer: 'Collisions', at: [0, 6], rows: ['################', '#.............##'], legend: { '#': 'dirt', '.': 0 } },
		{ op: 'addEntity', level: 'Cave_1', entity: 'Chest', cell: [2, 5], ref: 'loot', fields: { content: ['Gem'] } },
		{ op: 'updateEntity', ref: 'loot', cell: [3, 5] },
	]);
	assert.equal(r.saved, true);
	const l = level(load(file), 'Cave_1');
	assert.deepEqual([l.worldX, l.worldY, l.pxWid, l.pxHei, l.useAutoIdentifier], [2000, 0, 256, 128, false]);
	const col = layer(l, 'Collisions');
	assert.equal(col.intGridCsv.length, 16 * 8);
	assert.equal(col.intGridCsv.filter(v => v === 1).length, 19);
	assert.ok(col.autoLayerTiles.length > 0, 'auto-layer rules were applied');
	const [chest] = layer(l, 'Entities').entityInstances;
	assert.deepEqual(chest.__grid, [3, 5]);
	assert.deepEqual(chest.px, [56, 96]); // pivot 0.5,1
	assert.deepEqual(field(chest, 'content'), ['Gem']);
	assert.equal(r.refs.loot, chest.iid);

	const again = read(file);
	assert.equal((await cli(['rebuild', file])).code, 0);
	assert.equal(read(file), again, 'saved auto-layers are already up to date');
	assert.equal((await cli(['validate', file])).code, 0);
});

test('dry run writes nothing', async t => {
	const file = sample(t, PLAT), before = read(file);
	const r = await ok(file, [cave], '--dry-run');
	assert.equal(r.saved, false);
	assert.equal(read(file), before);
	assert.deepEqual(fs.readdirSync(path.dirname(file)).sort(), [PLAT + '.ldtk', 'atlas']);
});

test('one bad operation cancels the whole batch', async t => {
	const file = sample(t, PLAT);
	await fails(file, [cave, { op: 'paintIntGrid', level: 'Cave_1', layer: 'Collisions', cells: [[0, 0]], value: 'lava' }], /ops\[1\].*lava.*dirt/s);
});

test('bad input is rejected with useful messages', async t => {
	const file = sample(t, PLAT);
	const L = 'Top', paint = { op: 'paintIntGrid', level: L, layer: 'Collisions' };
	const cases = [
		[{ op: 'nope' }, /Unknown operation.*createLevel/s],
		[{ ...paint, level: 'Topp', cells: [[0, 0]], value: 1 }, /Topp.*Bottom/s],
		[{ ...paint, layer: 'Nope', cells: [[0, 0]], value: 1 }, /Nope.*Collisions/s],
		[{ ...paint, layer: 'Entities', cells: [[0, 0]], value: 1 }, /IntGrid/],
		[{ ...paint, cells: [[999, 0]], value: 1 }, /outside/],
		[{ ...paint, rect: [40, 0, 5, 1], value: 1 }, /outside/],
		[{ ...paint, rows: ['?'], legend: { '#': 1 } }, /legend/],
		[{ ...paint, value: 1 }, /cells.*rect.*rows/s],
		[{ ...paint, cells: [[0, 0]], value: 1, colour: 2 }, /colour/],
		[{ ...paint, cells: [[0.5, 0]], value: 1 }, /whole number/],
		[{ op: 'createLevel', id: 'Top', x: 0, y: 0 }, /already/],
		[{ op: 'createLevel', id: 'New' }, /"x"/],
		[{ op: 'createLevel', id: 'New', x: 0, y: 0, width: 0 }, /width/],
		[{ op: 'addEntity', level: L, entity: 'Ghost', cell: [1, 1] }, /Ghost.*Chest/s],
		[{ op: 'addEntity', level: L, entity: 'Chest', cell: [500, 1] }, /outside/],
		[{ op: 'addEntity', level: L, entity: 'Chest', cell: [1, 1], fields: { content: ['Nuke'] } }, /Nuke.*Gem/s],
		[{ op: 'addEntity', level: L, entity: 'Chest', cell: [1, 1], fields: { content: 'Gem' } }, /array/],
		[{ op: 'addEntity', level: L, entity: 'Chest', cell: [1, 1], fields: { nope: 1 } }, /nope.*content/s],
		[{ op: 'addEntity', level: L, entity: 'Chest', cell: [1, 1], width: 50 }, /resiz/],
		[{ op: 'addEntity', level: L, entity: 'Player', cell: [1, 1] }, /limit/i],
		[{ op: 'updateEntity', ref: 'ghost', cell: [1, 1] }, /ghost/],
		[{ op: 'deleteEntity', iid: 'xx' }, /xx/],
	];
	await Promise.all(cases.map(([op, re]) => fails(file, [op], re)));
});

test('malformed input', async t => {
	const file = sample(t, PLAT);
	for (const input of ['{oops', '[]', '{"ops":3}']) {
		const r = await cli(['apply', file, '-'], { input });
		assert.notEqual(r.code, 0);
		assert.equal(r.json.ok, false);
	}
	assert.equal((await cli([])).code, 2);
	assert.equal((await cli(['bogus', file])).code, 2);
	assert.equal((await cli(['inspect', file, '--bogus'])).code, 2);
	assert.equal((await cli(['inspect', file + 'x'])).code, 1);
	assert.equal((await cli(['--help'])).code, 0);
});

test('older projects are refused', async t => {
	const file = sample(t, PLAT);
	fs.writeFileSync(file, read(file).replace('"jsonVersion": "1.5.3"', '"jsonVersion": "1.4.0"'));
	await fails(file, [cave], /1\.4\.0/);
	fs.writeFileSync(file, read(file).replace('"jsonVersion": "1.4.0"', '"jsonVersion": "9.0.0"'));
	await fails(file, [cave], /9\.0\.0/);
});

test('level settings, resize, duplicate, delete', async t => {
	const file = sample(t, PLAT);
	const before = level(load(file), 'Top');
	await ok(file, [
		{ op: 'updateLevel', level: 'Top', id: 'Attic', x: 5000, depth: 1, width: 336, bgColor: '#112233' },
		{ op: 'duplicateLevel', level: 'Bottom', id: 'Bottom_copy', x: 5000, y: 5000 },
		{ op: 'deleteLevel', level: 'World_Level_3' },
	]);
	const json = load(file);
	assert.equal(level(json, 'Top'), undefined);
	const l = level(json, 'Attic');
	assert.deepEqual([l.worldX, l.worldY, l.worldDepth, l.pxWid, l.bgColor], [5000, before.worldY, 1, 336, '#112233']);
	const a = layer(before, 'Collisions'), b = layer(l, 'Collisions');
	assert.equal(b.__cWid, 21);
	for (let y = 0; y < b.__cHei; y++)
		assert.deepEqual(b.intGridCsv.slice(y * 21, y * 21 + 21), a.intGridCsv.slice(y * a.__cWid, y * a.__cWid + 21));
	assert.equal(json.levels.length, 4);
	const src = level(json, 'Bottom'), copy = level(json, 'Bottom_copy');
	assert.notEqual(copy.iid, src.iid);
	assert.notEqual(layer(copy, 'Entities').entityInstances[0].iid, layer(src, 'Entities').entityInstances[0].iid);
	assert.deepEqual(layer(copy, 'Collisions').autoLayerTiles, layer(src, 'Collisions').autoLayerTiles);
	const iids = new Set(json.levels.map(l => l.iid));
	for (const l of json.levels) for (const n of l.__neighbours) assert.ok(iids.has(n.levelIid), 'no neighbour points at a deleted level');
});

test('GridVania alignment and neighbours', async t => {
	const file = sample(t, VANIA);
	await fails(file, [{ op: 'createLevel', id: 'A', x: 10, y: 0, width: 256, height: 256 }], /256/);
	await ok(file, [{ op: 'createLevel', id: 'A', x: 0, y: -256, width: 256, height: 256 }, { op: 'setLevelFields', level: 'A', fields: { roomType: null } }]);
	const json = load(file), a = level(json, 'A'), e = level(json, 'Entrance');
	assert.ok(e.__neighbours.some(n => n.levelIid === a.iid && n.dir === 'n'));
	assert.ok(a.__neighbours.some(n => n.levelIid === e.iid && n.dir === 's'));
});

test('linear worlds use "after"', async t => {
	const file = sample(t, 'SeparateLevelFiles'), dir = file.slice(0, -5);
	const others = f => read(path.join(dir, f));
	const l0 = others('World_Level_0.ldtkl');
	await ok(file, [
		{ op: 'createLevel', id: 'Mid', after: 'World_Level_1' },
		{ op: 'paintIntGrid', level: 'Mid', layer: 'IntGrid', rect: [0, 0, 3, 2], value: 'walls' },
		{ op: 'deleteLevel', level: 'World_Level_2' },
	]);
	const json = load(file);
	assert.equal(json.levels[2].identifier, 'Mid');
	assert.equal(json.levels[2].layerInstances, null);
	const files = fs.readdirSync(dir).sort();
	assert.deepEqual(files, json.levels.map(l => path.basename(l.externalRelPath)).sort());
	const mid = JSON.parse(others('Mid.ldtkl'));
	assert.equal(mid.layerInstances[0].intGridCsv.filter(v => v === 1).length, 6);
	assert.equal(others('World_Level_0.ldtkl'), l0);
	assert.equal((await cli(['validate', file])).code, 0);
	const text = await cli(['render-text', file, '--level', 'Mid']);
	assert.match(text.stdout, /111\.\./);
});

test('auto-named levels keep their loaded name during a batch', async t => {
	const file = sample(t, 'SeparateLevelFiles');
	const iids = load(file).levels.map(l => l.iid);
	const r = await ok(file, [
		{ op: 'createLevel', after: 'World_Level_0' }, // shifts all following names
		{ op: 'paintIntGrid', level: 'World_Level_1', layer: 'IntGrid', cells: [[0, 0]], value: 1 },
	]);
	assert.equal(r.operations[1].levelIid, iids[1]);
	assert.equal(r.operations[1].level, 'World_Level_2');
	assert.ok(r.warnings.some(w => /World_Level_1.*World_Level_2/.test(w)));
	assert.equal(JSON.parse(read(path.join(file.slice(0, -5), 'World_Level_2.ldtkl'))).iid, iids[1]);
	await fails(file, [{ op: 'deleteLevel', level: 'World_Level_1' }, { op: 'deleteLevel', level: 'World_Level_1' }], /deleted/);
});

test('missing level file is an error, never a blank level', async t => {
	const file = sample(t, 'SeparateLevelFiles');
	fs.rmSync(path.join(file.slice(0, -5), 'World_Level_1.ldtkl'));
	await fails(file, [{ op: 'createLevel', id: 'New' }], /World_Level_1/);
});

test('entity fields of every type', async t => {
	const file = sample(t, ALL);
	const fields = {
		Integer: 5, Float: 2, Boolean: true, String_singleLine: 'it\'s "quoted" \\ ok', String_multiLines: 'a\nb "c" \\d', Color: '#ff0080',
	};
	const op = { op: 'addEntity', level: 'Autolayer', entity: 'EntityFieldsTest', cell: [3, 3], fields };
	const { refs } = await ok(file, [{ ...op, ref: 'e' }]);
	const find = () => layer(level(load(file), 'Autolayer'), 'Entities').entityInstances.find(e => e.iid === refs.e);
	const check = () => { for (const k in fields) assert.deepEqual(field(find(), k), k === 'Color' ? '#FF0080' : fields[k], k); };
	check();
	// Survives being loaded and saved again
	await ok(file, [{ op: 'updateLevel', level: 'Everything', depth: 0 }]);
	check();
	assert.equal((await cli(['rebuild', file])).code, 0);
	check();
	// Even when its level isn't the edited one
	await ok(file, [{ op: 'paintIntGrid', level: 'Everything', layer: 'IntGrid_with_rules', cells: [[0, 0]], value: 1 }]);
	check();
});

test('clamped values warn', async t => {
	const file = sample(t, ENT);
	const r = await ok(file, [{ op: 'updateEntity', iid: layer(load(file).levels[0], 'Triggerables').entityInstances.find(e => e.__identifier === 'SpotLight').iid, fields: { radius: 99 } }]);
	assert.ok(r.warnings.some(w => /radius.*10/.test(w)));
});

test('entity references stay consistent', async t => {
	const file = sample(t, VANIA);
	const tele = json => json.levels.flatMap(l => layer(l, 'Entities').entityInstances).filter(e => e.__identifier === 'Teleport');
	const r = await ok(file, [
		{ op: 'addEntity', level: 'Entrance', entity: 'Teleport', cell: [5, 5], ref: 'a' },
		{ op: 'addEntity', level: 'Shop', entity: 'Teleport', cell: [5, 5], ref: 'b', fields: { destination: 'a' } },
	]);
	const get = iid => tele(load(file)).find(e => e.iid === iid);
	assert.equal(field(get(r.refs.b), 'destination').entityIid, r.refs.a);
	assert.equal(field(get(r.refs.a), 'destination').entityIid, r.refs.b, 'symmetrical reference');
	await ok(file, [{ op: 'deleteEntity', iid: r.refs.b }]);
	assert.equal(field(get(r.refs.a), 'destination'), null, 'reference in another level was cleared on disk');
	await fails(file, [{ op: 'updateEntity', iid: r.refs.a, fields: { destination: 'nobody' } }], /nobody/);
	const item = load(file).levels.flatMap(l => layer(l, 'Entities').entityInstances).find(e => e.__identifier === 'Item');
	await fails(file, [{ op: 'updateEntity', iid: r.refs.a, fields: { destination: item.iid } }], /Item/);
});

test('entity layer tags are enforced', async t => {
	const file = sample(t, ENT);
	await fails(file, [{ op: 'addEntity', level: 'Entities_demo', layer: 'GameEntities', entity: 'Button', cell: [1, 1] }], /tag/i);
	await ok(file, [{ op: 'addEntity', level: 'Entities_demo', layer: 'GameEntities', entity: 'Enemy', cell: [1, 1], width: 32, fields: { patrol: [[1, 2], [3, 4]] } }]);
});

test('paint and erase tiles', async t => {
	const file = sample(t, ALL), L = { level: 'Autolayer', layer: 'Tiles' };
	await ok(file, [
		{ op: 'paintTiles', ...L, rect: [0, 0, 2, 2], tile: [1, 0], flipX: true },
		{ op: 'paintTiles', ...L, rows: ['ab'], legend: { a: 3, b: null }, at: [0, 0] },
		{ op: 'eraseTiles', ...L, cells: [[0, 1]] },
	]);
	const tiles = layer(level(load(file), 'Autolayer'), 'Tiles').gridTiles;
	assert.deepEqual(tiles.map(g => [...g.px, g.t, g.f]).sort(), [[0, 0, 3, 0], [16, 16, 1, 1]]);
	await fails(file, [{ op: 'paintTiles', ...L, cells: [[0, 0]], tile: 999999 }], /tile/i);
});

test('backups are made when the project asks for them', async t => {
	const file = sample(t, PLAT);
	fs.writeFileSync(file, read(file).replace('"backupOnSave": false', '"backupOnSave": true'));
	const before = read(file);
	await ok(file, [cave]);
	const dir = path.join(file.slice(0, -5), 'backups');
	const [b] = fs.readdirSync(dir);
	assert.equal(read(path.join(dir, b, PLAT + '.ldtk')), before);
});

test('a change made by another program meanwhile is never overwritten', async t => {
	const file = sample(t, PLAT);
	const other = read(file).replace('"backupLimit": 10', '"backupLimit": 11');
	assert.notEqual(other, read(file));
	// The project is loaded first, then operations are read from stdin
	const r = await cli(['apply', file, '-'], { input: JSON.stringify({ ops: [cave] }), beforeInput: () => fs.writeFileSync(file, other) });
	assert.equal(r.code, 1);
	assert.match(r.json.error, /modified by another program/);
	assert.equal(read(file), other);
});

test('inspect and render-text', async t => {
	const file = sample(t, PLAT);
	const all = await cli(['inspect', file]);
	assert.deepEqual(all.json.layers.find(l => l.identifier === 'Collisions').intGridValues.map(v => v.identifier), ['dirt', 'stone', 'ladder']);
	assert.equal(all.json.levels.length, 4);
	assert.ok(all.json.entities.find(e => e.identifier === 'Chest').fields[0].enumValues.includes('Gem'));
	const one = await cli(['inspect', file, '--level', 'Top']);
	assert.equal(one.json.level.entities.length, 6);
	const txt = await cli(['render-text', file, '--level', 'Top']);
	assert.equal(txt.code, 0, txt.stderr);
	const src = layer(level(load(file), 'Top'), 'Collisions');
	for (let y = 0; y < src.__cHei; y++)
		assert.ok(txt.stdout.includes(src.intGridCsv.slice(y * src.__cWid, (y + 1) * src.__cWid).join('').replaceAll('0', '.')));
	assert.match(txt.stdout, /1.*dirt/);
	assert.match(txt.stdout, /Chest|Mob|Door/);
});
