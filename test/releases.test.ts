import { afterEach, beforeEach, describe, it } from 'vitest';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import JSZip from 'jszip';

import { loadReleases } from '../server/releases.ts';

describe('releases', () => {
    let dir = '';
    beforeEach(() => {
        dir = mkdtempSync(join(tmpdir(), 'onlywands-releases-'));
    });
    afterEach(() => rmSync(dir, { recursive: true, force: true }));

    // Loading only reads the files; their contents matter when a download is built.
    const add = (name: string) => writeFileSync(join(dir, name), '');
    const load = () => loadReleases({ dir, publicUrl: 'https://example.com' });

    it('lists versions newest first, by the rules of semantic versioning', () => {
        for (const version of ['1.2.9', '1.2.10', '1.2.10-beta', '1.2.10-beta.2', '1.10.0']) {
            add(`streamer_wands--${version}.zip`);
        }
        assert.deepEqual(load().versions, [
            '1.10.0',
            '1.2.10',
            '1.2.10-beta.2',
            '1.2.10-beta',
            '1.2.9',
        ]);
    });

    it('takes no notice of other files', () => {
        add('streamer_wands--1.0.0.zip');
        add('README.md');
        add('something-else.zip');
        assert.deepEqual(load().versions, ['1.0.0']);
    });

    it('refuses to start with a release whose version it cannot order', () => {
        add('streamer_wands--latest.zip');
        assert.throws(load, /"latest" is not a semantic version/);
    });

    it('puts the token where each version looks for it, and nowhere else', async () => {
        const packed = new JSZip();
        packed.file('streamer_wands/token.lua', 'placeholder');
        const release = await packed.generateAsync({ type: 'nodebuffer' });
        for (const version of ['1.2.11', '1.2.12']) {
            writeFileSync(join(dir, `streamer_wands--${version}.zip`), release);
        }
        /** The files of a download that have the token or the address in them. */
        const personal = async (version: string) => {
            const download = await load().build(version, { token: 'TOKEN', statsLua: null });
            const files = Object.values((await JSZip.loadAsync(download!)).files);
            const found: Record<string, string> = {};
            for (const file of files.filter((f) => !f.dir)) {
                const text = await file.async('string');
                if (/TOKEN|wss?:/.test(text)) found[file.name] = text;
            }
            return found;
        };

        assert.deepEqual(await personal('1.2.11'), {
            'streamer_wands/token.lua': 'return "TOKEN"',
            'streamer_wands/files/ws/host.lua':
                'local token = dofile("mods/streamer_wands/token.lua")\n' +
                'HOST_URL = "wss://example.com/" .. token\n',
        });
        assert.deepEqual(await personal('1.2.12'), {
            'streamer_wands/files/ws/host.secret': 'wss://example.com/TOKEN',
        });
    });

    it('refuses to start with no releases at all', () => {
        assert.throws(load, /no mod releases/);
    });

    it('has nothing to build for a version it does not have', async () => {
        add('streamer_wands--1.0.0.zip');
        assert.equal(await load().build('2.0.0', { token: 't', statsLua: null }), null);
    });
});
