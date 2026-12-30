---
name: slopitect-extract
description: How to pull pictures, sounds, models and text out of APKs, zips, tar.gz files and folders the person put in extract/in/, for testing in the workshop (extractor.gd).
---

# Extracting assets for local testing

extractor.gd opens files the person put on the headset themselves and copies
out what's inside, so they can try those assets in the workshop. Use it when
the person asks what's in a file, wants a picture or sound out of one, or
wants to test an asset from a file they've put in place.

Only the person's own local files: it reads nothing but the Slopitect
folder's `extract/in/`. You can't fetch sources from the internet or from
other apps for it. What it pulls out stays on the headset: never send it
anywhere, never put it in a module, a skill, a project backup or a message
outside the headset, and don't paste file contents into chat beyond a short
description.

If `extract_sources` fails with "unknown command", extractor.gd isn't
loaded: tell the person (they load it from the PC). If it says it's waiting
for lib, lib.gd isn't loaded.

## Folders

- `extract/in/`: sources. The person puts them there from the PC
  (`.\adb push "C:\path\to\file.apk" /sdcard/Slopitect/extract/in/`).
  A file elsewhere on the headset can be copied in with `files_copy`
  (`to: "extract/in/NAME"`); outside the Slopitect folder that asks the
  person's Yes, and blocked folders can't be reached at all. Don't try to
  get around either.
- `extract/out/SOURCE/`: what's copied out, folders kept. A file inside an
  archive inside the source goes in `ARCHIVE.d/` (so
  `pack.apk!/assets/inner.zip!/a.png` lands at
  `extract/out/pack.apk/pack.apk.d/assets/inner.zip.d/a.png`).
- `extract/thumbs/`, `extract/tmp/`: the extractor's own; leave them alone.

## What it opens and lists

- Sources: zip and everything built on it (apk, jar, obb, pk3, aab), gzip,
  tar, plain folders, and archives inside those (3 deep).
- Kinds: `image` (png jpg webp bmp tga dds ktx), `sound` (ogg vorbis,
  wav, mp3), `model` (glb gltf fbx obj), `text`, `archive`, `other`. It goes
  by a file's first bytes, so a file with a wrong name or no name is still
  known.
- Only general file formats. It has no reader for any one game's or
  engine's own pack format. If the person wants one, tell them it doesn't
  exist and that adding one is their decision to make with the PC side.
  Don't write such a reader yourself.

## Commands

All of them reply with `ok` and an `error` that says what was wrong.

1. `extract_sources`: the names in `extract/in/` (`folder: true` for
   folders).
2. `extract_open` `{"source": NAME}`: opens one and lists everything (it
   waits until listing is done). The reply has `count`, `kinds` (count per
   kind) and `problems`. One source is open at a time; opening another
   replaces it.
3. `extract_list` `{"kind": "image", "match": "wood", "page": 1}` (all
   optional): 50 entries a page, each with `index`, `name`, `kind`, `size`.
   Use `match` instead of paging through everything.
4. `extract_run` copies files to `extract/out/SOURCE/`: `{"kind": "sound"}`,
   `{"match": "tex/"}`, or `{"names": [exact names from extract_list]}`.
   With nothing, it copies everything. The reply has `count`, `failed` and
   `folder`. Copy only what the person asked for, not whole APKs by
   default.
5. `extract_status`: the open source, counts, the job running, the last
   thing it did and the settings.
6. `extract_set` `{"carve": true}`: also search files it doesn't know
   (`other`) for PNG, JPEG, WebP, Ogg and WAV files inside them. Found ones
   are listed as `FILE#OFFSET.png` and so on. It's slow on big sources (a
   700 MB APK takes several times longer than the 11 s it takes on a PC),
   so turn it on only when the person wants it, open the source again,
   then turn it off. `{"thumbnails": false}` stops making tile pictures.
7. `extract_do` drives the window the person sees: `{"act": "show"}`,
   `"open"` with `source`, `"kind"` with `kind`, `"pick"` with `index`,
   `"play"`, `"texture"`, `"place"`, `"extract"` (the kind shown), `"stop"`
   (stops a long job), `"hide"`.

Only one job runs at a time. A reply saying it's busy means wait, check
`extract_status`, or `extract_do {"act": "stop"}` if the person wants it
stopped.

## Using what comes out

- **Hear a sound:** `extract_do {"act": "pick", "index": N}` on a sound
  plays it through audio.gd (no copy needed). Without audio.gd it says so.
  An Ogg in another codec (Opus) is listed as `other` and can't play.
- **A picture on a shape:** pick the shape (`inspect_select {"name": ...}`
  or the person's Inspect tool), then `extract_do {"act": "pick", "index":
  N}` on the picture and `extract_do {"act": "texture"}`. It's saved as a
  PNG under `downloads/extracted/SOURCE/` and put on through textures.gd,
  so it's saved with the world. For more shapes, call `textures_apply` with
  that same `downloads/` path (the reply of `textures_status` shows it).
  This needs textures.gd and inspect.gd.
- **A model in the world** (glb, gltf, fbx): `extract_do {"act": "pick",
  "index": N}` on it, then `extract_do {"act": "place"}`. It's copied out
  (a .gltf with the .bin and pictures it points to) and placed about 1.5 m
  in front of the person through assets.gd, and it's saved with the world.
  Then move it with `assets_move` like any placed model (`assets_placed`
  lists it, with its `file`). Or, after `extract_run` has copied it, call
  `assets_place {"file": "SOURCE/..."}` with its path under `extract/out/`.
  OBJ files are copy-only (Godot can't load them while running). This needs
  assets.gd.
- **Text** (json, xml, cfg...): copy it out, then read it with
  `files_read` on its `extract/out/...` path, in parts if it's big.

## A typical run

```
extract_sources                         -> ["pack.apk"]
extract_open {"source": "pack.apk"}     -> 567 files: image 275, text 223...
extract_list {"kind": "image", "match": "icon"}
extract_run {"names": ["pack.apk!/res/icon.png"]}
                                        -> extract/out/pack.apk/pack.apk.d/res/icon.png
```

Tell the person how many files of each kind there are and where the copies
went. Don't list hundreds of names.
