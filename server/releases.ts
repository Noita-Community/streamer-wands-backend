// The mod downloads. Each release of the mod is a zip in the releases directory, named
// streamer_wands--<version>.zip and holding one folder, streamer_wands/, which is what the game
// expects to find in its mods directory. scripts/pack-mod.ts makes them, and they are committed.
//
// A download is one of those zips with the files that differ per streamer and per server added:
//
//   version.lua            the release's version, which the mod reports back
//   stats.lua              the streamer's kill statistics, when they uploaded their stats file
//   files/ws/host.secret   the websocket address of this server, ending in the streamer's mod token
//
// Versions before 1.2.12 read the address and the token from Lua files instead, which any other
// mod in the game can read too. They get these in place of host.secret:
//
//   token.lua              the streamer's mod token
//   files/ws/host.lua      the websocket address of this server
//
// The release's own entries are copied into the download as they are, still compressed. Only
// the added files are compressed per download.

import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import JSZip from 'jszip';
import semver from 'semver';

import { websocketOrigin } from './ws.ts';

const FOLDER = 'streamer_wands';
/** The first version that reads its address and token from host.secret. */
const FIRST_WITH_HOST_SECRET = '1.2.12';
const RELEASE_FILE = /^streamer_wands--(.+)\.zip$/;

/** What a release zip of this version is called, in the releases directory and as a download. */
export const releaseFilename = (version: string): string => `${FOLDER}--${version}.zip`;

export type Personal = {
    /** The streamer's mod token */
    token: string;
    /** Lua source defining the `stats` table; null when the streamer uploaded no stats file */
    statsLua: string | null;
};

export type Releases = ReturnType<typeof loadReleases>;

export function loadReleases(options: {
    /** Directory holding the release zips */
    dir: string;
    /** Origin of this site, e.g. https://onlywands.com. The mod connects to it by websocket. */
    publicUrl: string;
}) {
    const { dir, publicUrl } = options;

    // Read once. The directory only changes with a new deployment.
    const zips = new Map<string, Buffer>();
    for (const name of readdirSync(dir)) {
        const version = RELEASE_FILE.exec(name)?.[1];
        if (!version) continue;
        // Versions are ordered by the rules of semantic versioning, so each has to be one.
        if (!semver.valid(version)) {
            throw new Error(`${join(dir, name)}: "${version}" is not a semantic version`);
        }
        zips.set(version, readFileSync(join(dir, name)));
    }
    if (zips.size === 0) throw new Error(`no mod releases in ${dir}`);

    const origin = websocketOrigin(publicUrl);
    // For the versions without host.secret. The mod appends its token to make the full address.
    const hostLua = [
        'local token = dofile("mods/streamer_wands/token.lua")',
        `HOST_URL = "${origin}/" .. token`,
        '',
    ].join('\n');

    return {
        /** Every version there is, newest first. */
        versions: semver.rsort([...zips.keys()]),

        /** The download of one version for one streamer; null if there is no such version. */
        async build(version: string, { token, statsLua }: Personal): Promise<Buffer | null> {
            const release = zips.get(version);
            if (!release) return null;
            const zip = await JSZip.loadAsync(release);
            zip.file(`${FOLDER}/version.lua`, `return "${version}"`);
            zip.file(`${FOLDER}/stats.lua`, statsLua ?? 'stats = {}');
            if (semver.gte(version, FIRST_WITH_HOST_SECRET)) {
                // The token must be in no other file: this is the one that other mods cannot read.
                zip.file(`${FOLDER}/files/ws/host.secret`, `${origin}/${token}`);
            } else {
                zip.file(`${FOLDER}/token.lua`, `return "${token}"`);
                zip.file(`${FOLDER}/files/ws/host.lua`, hostLua);
            }
            // DEFLATE is how the releases are compressed, and naming it here is what makes
            // JSZip copy their entries through untouched rather than inflate them.
            return zip.generateAsync({ type: 'nodebuffer', compression: 'DEFLATE' });
        },
    };
}
