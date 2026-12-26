// The command line tool must produce exactly what the editor saves.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { cli, apply, sample, samples, read, load, level, layer, stable, CLI } from './helpers.mjs';

for (const name of samples())
	test(`rebuild matches the editor output: ${name}`, async t => {
		const file = sample(t, name);
		const before = read(file);
		const r = await cli(['rebuild', file]);
		assert.equal(r.code, 0, r.stderr);
		assert.equal(stable(read(file)), stable(before));
	});

test('separate level files are unchanged by a rebuild', async t => {
	const file = sample(t, 'SeparateLevelFiles');
	const dir = file.slice(0, -5);
	const snap = () => fs.readdirSync(dir).sort().map(f => [f, read(path.join(dir, f))]);
	const before = snap();
	assert.equal((await cli(['rebuild', file])).code, 0);
	assert.deepEqual(snap(), before);
});

test('erasing then repainting a level restores the same auto-layer tiles', async t => {
	const file = sample(t, 'Typical_2D_platformer_example');
	const id = 'Your_typical_2D_platformer';
	const before = level(load(file), id);
	const src = layer(before, 'Collisions');
	const rows = [];
	for (let y = 0; y < src.__cHei; y++)
		rows.push(src.intGridCsv.slice(y * src.__cWid, (y + 1) * src.__cWid).join(''));

	let r = await apply(file, [{ op: 'paintIntGrid', level: id, layer: 'Collisions', rect: [0, 0, src.__cWid, src.__cHei], value: 0 }]);
	assert.equal(r.code, 0, r.stderr);
	assert.notDeepEqual(level(load(file), id).layerInstances, before.layerInstances);

	r = await apply(file, [{ op: 'paintIntGrid', level: id, layer: 'Collisions', rows, legend: { 0: 0, 1: 'dirt', 2: 'ladder', 3: 3 } }]);
	assert.equal(r.code, 0, r.stderr);
	assert.deepEqual(level(load(file), id), before);
});

test('cached tile data survives a missing image', async t => {
	const file = sample(t, 'WorldMap_Free_layout');
	fs.rmSync(path.join(path.dirname(file), 'atlas'), { recursive: true });
	const before = read(file);
	const r = await cli(['rebuild', file]);
	assert.equal(r.code, 0, r.stderr);
	assert.equal(stable(read(file)), stable(before));
});

test('background info survives a missing image', async t => {
	const file = sample(t, 'Test_file_for_API_showing_all_features');
	fs.rmSync(path.join(path.dirname(file), 'atlas'), { recursive: true });
	const before = load(file);
	const r = await cli(['rebuild', file]);
	assert.equal(r.code, 0, r.stderr);
	assert.deepEqual(load(file).levels, before.levels);
	assert.ok(r.json.warnings.length > 0);
});

test('bundle is standalone', async t => {
	const file = sample(t, 'AutoLayers_1_basic');
	const script = path.join(path.dirname(file), 'moved.js');
	fs.copyFileSync(CLI, script);
	assert.doesNotMatch(read(CLI), /require\("(electron|codemirror|sortablejs)/);
	const r = await cli(['inspect', file], { script, cwd: path.dirname(file) });
	assert.equal(r.code, 0, r.stderr);
});
