// Checks the renovate.json custom manager against the real Dockerfile: both
// upstream pins are extracted with their commits, an update rewrites a tag and
// its commit together without touching the other pin, and the base images
// stay visible to the dockerfile manager. Run inside the Renovate image (see
// .github/workflows/renovate.yml), which provides these internal modules.
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { GlobalConfig } from '/usr/local/renovate/dist/config/global.js';
import { init } from '/usr/local/renovate/dist/logger/index.js';
import { extractPackageFile as extractDockerfile } from '/usr/local/renovate/dist/modules/manager/dockerfile/extract.js';
import { extractPackageFile } from '/usr/local/renovate/dist/modules/manager/custom/regex/index.js';
import { doAutoReplace } from '/usr/local/renovate/dist/workers/repository/update/branch/auto-replace.js';

await init();
const packageFile = 'Dockerfile';
const config = JSON.parse(await readFile('/workspace/renovate.json', 'utf8'));
const content = await readFile(`/workspace/${packageFile}`, 'utf8');
const manager = config.customManagers.find((item) =>
    item.managerFilePatterns.some((pattern) => new RegExp(pattern.slice(1, -1)).test(packageFile)));
const deps = extractPackageFile(content, packageFile, manager).deps;
assert.deepEqual(deps.map((dep) => [dep.datasource, dep.depName]), [
    ['github-tags', 'amnezia-vpn/amneziawg-go'],
    ['github-tags', 'amnezia-vpn/amneziawg-tools'],
]);
for (const dep of deps) {
    assert.match(dep.currentValue, /^v\d+\.\d+\.\d+$/);
    assert.match(dep.currentDigest, /^[a-f0-9]{40}$/);
}

// Every base image is pinned by tag and digest so Renovate can move both.
const images = extractDockerfile(content, packageFile, {}).deps.filter((dep) => dep.depType !== 'syntax');
assert.deepEqual([...new Set(images.map((dep) => dep.depName))].sort(), ['alpine', 'golang']);
for (const image of images) {
    assert.ok(image.currentValue, `${image.depName} has no tag`);
    assert.match(image.currentDigest, /^sha256:[a-f0-9]{64}$/, `${image.depName} is not pinned by digest`);
}

const dir = await mkdtemp(join(tmpdir(), 'amneziawg-renovate-test-'));
try {
    await writeFile(join(dir, packageFile), content);
    GlobalConfig.set({ localDir: dir });
    const newDigest = 'b'.repeat(40);
    const update = {
        ...manager,
        ...deps[1],
        manager: 'regex',
        packageFile,
        depIndex: 1,
        newValue: 'v9.9.20990101',
        newDigest,
    };
    const updated = await doAutoReplace(update, content, false);
    assert.ok(updated.includes(`ARG AWG_TOOLS_VERSION=v9.9.20990101\nARG AWG_TOOLS_COMMIT=${newDigest}\n`));
    assert.ok(updated.includes(`ARG AWG_GO_VERSION=${deps[0].currentValue}\nARG AWG_GO_COMMIT=${deps[0].currentDigest}\n`));
} finally {
    await rm(dir, { recursive: true, force: true });
}
console.log('Renovate extraction and replacement passed');
