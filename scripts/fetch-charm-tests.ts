// Downloads Charm's own test suite so it can run against charm-devtools in Studio
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const REPO = "littensy/charm";
const TEST_FRAMEWORK_GIST = "littensy/fa9afcc5d66d25e86538634982be4ee4";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const outDir = join(root, "test", "charm-tests");

type ContentEntry = { name: string; type: string; sha: string; download_url: string | null };
type CommitEntry = { sha: string; commit: { message: string } };

async function request<T>(url: string): Promise<T> {
	const headers: Record<string, string> = { Accept: "application/vnd.github+json" };
	const token = process.env.GITHUB_TOKEN ?? process.env.GH_TOKEN;
	if (token) headers.Authorization = `Bearer ${token}`;

	const response = await fetch(url, { headers });
	if (!response.ok) throw new Error(`GET ${url} failed: ${response.status} ${await response.text()}`);
	return (await response.json()) as T;
}

async function download(url: string) {
	const response = await fetch(url);
	if (!response.ok) throw new Error(`GET ${url} failed: ${response.status}`);
	return response.text();
}

async function resolveRef(version: string) {
	if (process.env.CHARM_REF) return process.env.CHARM_REF;

	const commits = await request<CommitEntry[]>(
		`https://api.github.com/repos/${REPO}/commits?path=packages/charm/package.json&per_page=100`,
	);
	const release = commits.find(({ commit }) => commit.message.split("\n")[0] === `release: charm v${version}`);
	if (!release) throw new Error(`could not find the release commit for charm v${version}; set CHARM_REF manually`);
	return release.sha;
}

const { version } = JSON.parse(readFileSync(join(root, "node_modules", "@rbxts", "charm", "package.json"), "utf8")) as {
	version: string;
};
const ref = await resolveRef(version);
console.log(`fetching charm v${version} tests (${REPO}@${ref.slice(0, 10)})`);

const testFiles = await request<ContentEntry[]>(
	`https://api.github.com/repos/${REPO}/contents/packages/charm/test?ref=${ref}`,
);
const testsDir = await request<ContentEntry[]>(`https://api.github.com/repos/${REPO}/contents/tests?ref=${ref}`);
const framework = testsDir.find((entry) => entry.name === "test");
if (!framework) throw new Error("could not find the tests/test submodule");

rmSync(outDir, { recursive: true, force: true });
mkdirSync(join(outDir, "charm"), { recursive: true });

for (const file of testFiles) {
	if (file.type !== "file" || !file.download_url) continue;
	writeFileSync(join(outDir, "charm", file.name), await download(file.download_url));
}

writeFileSync(
	join(outDir, "test.luau"),
	await download(`https://gist.githubusercontent.com/${TEST_FRAMEWORK_GIST}/raw/${framework.sha}/init.luau`),
);
writeFileSync(join(outDir, "VERSION"), `charm v${version}\n${REPO}@${ref}\n`);

console.log(`wrote ${testFiles.length} files to ${outDir}`);
