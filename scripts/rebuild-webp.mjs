// Rebuild the vendored WebP archives without configure's temporary-file cleanup.
// Usage: node scripts/rebuild-webp.mjs .build/libwebp-1.6.0
// This script never deletes files. It uses a fresh object directory per run.
import { readdirSync, mkdirSync } from "node:fs";
import { resolve, dirname, basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync, spawn } from "node:child_process";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const source = resolve(process.argv[2]);
const objectRoot = join(root, ".build", `webp-objects-${process.pid}`);
mkdirSync(objectRoot, { recursive: true });
const sdk = execFileSync("xcrun", ["--show-sdk-path"], { encoding: "utf8" }).trim();
const groups = [
    { name: "libwebp.a", folders: ["src/dec", "src/enc", "src/dsp", "src/utils"] },
    { name: "libsharpyuv.a", folders: ["sharpyuv"] }
];
for (const group of groups) {
    const files = group.folders.flatMap(folder => readdirSync(join(source, folder)).filter(name => name.endsWith(".c")).map(name => join(source, folder, name)));
    const objects = files.map(file => join(objectRoot, `${group.name}-${basename(dirname(file))}-${basename(file, ".c")}.o`));
    let index = 0;
    async function worker() {
        while (index < files.length) {
            const i = index++;
            await new Promise((accept, reject) => {
                const child = spawn("xcrun", ["clang", "-O3", "-std=c99", "-arch", "arm64", "-isysroot", sdk,
                    "-mmacosx-version-min=13.0", "-DWEBP_USE_THREAD", "-I", source, "-I", join(source, "src"),
                    "-c", files[i], "-o", objects[i]], { stdio: "inherit" });
                child.on("error", reject);
                child.on("exit", code => code === 0 ? accept() : reject(new Error(`Compile failed: ${files[i]}`)));
            });
        }
    }
    await Promise.all(Array.from({ length: 6 }, worker));
    execFileSync("xcrun", ["libtool", "-static", "-o", join(root, "Vendor", "WebP", group.name), ...objects], { stdio: "inherit" });
    console.log(`Built ${group.name}: ${files.length} files, arm64, macOS 13+`);
}
