import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
export const CLI = path.join(root, 'app/extraFiles/cli/ldtk-cli.js');
export const SAMPLES = path.join(root, 'app/extraFiles/samples');

/** Copy a sample (with its images and level files) to a temp dir. The originals are never touched. */
export function sample(t, name) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ldtk cli '));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	const file = path.join(dir, name + '.ldtk');
	fs.copyFileSync(path.join(SAMPLES, name + '.ldtk'), file);
	for (const sub of ['atlas', name])
		if (fs.existsSync(path.join(SAMPLES, sub)))
			fs.cpSync(path.join(SAMPLES, sub), path.join(dir, sub), { recursive: true });
	return file;
}

export function cli(args, { input, cwd, script = CLI, beforeInput } = {}) {
	return new Promise((resolve, reject) => {
		const p = spawn(process.execPath, [script, ...args], { cwd, timeout: 20000 });
		let stdout = '', stderr = '';
		p.stdout.on('data', d => stdout += d);
		p.stderr.on('data', d => stderr += d);
		p.on('error', reject);
		p.on('close', code => {
			let json = null;
			try { json = JSON.parse(code === 0 ? stdout : stderr); } catch { }
			resolve({ code, stdout, stderr, json });
		});
		if (beforeInput)
			setTimeout(() => { beforeInput(); p.stdin.end(input); }, 1000); // plenty of time to load the project
		else
			p.stdin.end(input ?? '');
	});
}

export const apply = (file, ops, ...flags) => cli(['apply', file, '-', ...flags], { input: JSON.stringify({ ops }) });
export const read = file => fs.readFileSync(file, 'utf8');
export const load = file => JSON.parse(read(file));
export const level = (json, id) => json.levels.find(l => l.identifier === id);
export const layer = (lvl, id) => lvl.layerInstances.find(l => l.__identifier === id);
export const field = (o, id) => o.fieldInstances.find(f => f.__identifier === id).__value;
export const samples = () => fs.readdirSync(SAMPLES).filter(f => f.endsWith('.ldtk')).map(f => f.slice(0, -5));

/** Drop the build stamp, the only thing allowed to differ from what the editor saved */
export const stable = s => s.replace(/"appBuildId": *[\d.]+/, '');
