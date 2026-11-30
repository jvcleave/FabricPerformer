# Fabric Performer

Play MessCharacterCreator recordings on mapped USDZ characters in Fabric Editor. Use the bundled Default Human, select your own model, or cast different characters on individual dancers.

## Play the first example

1. In Fabric Editor with the plug-in installed, open [Character-sample.fabric](FabricScenes/Character-sample.fabric) and play the graph. The bundled **Default Human** follows the included 25-second Coup Aerobic capture. The model, recording, light, and camera are included.
2. Open **Performer → Settings → Choose Character Model** and select a mapped Human USDZ exported from MessCharacterCreator. The new character follows the same recording. **Use Default Human** restores the original model.
3. To try two models, open [Character Switching.fabric](FabricScenes/Character%20Switching/Character%20Switching.fabric). Both models are included. Change **Frames per Character** in **Published** to set how often they swap while the motion continues.

For installation, see [Build and install](#build-and-install). For inlet types, defaults, ranges, and output values, see the [node port reference](Documentation/NodePorts.md).

## Use your own recording

### Motion Data

Add **Motion Data** from **Utility**, open **Settings → Choose Motion Recording**, and select your export. One **Motion Frame** outlet can drive several Performers or stages in sync.

| Motion source | What you can do in Fabric |
| --- | --- |
| MessCharacterCreator Motion Clip Session (`.bvh`) | Animate one mapped Human with the take’s joint motion and root travel. The target keeps its own bone lengths. |
| Compact CoMotion v3 (`.messcapture`, a folder containing `frames.bin`, or the pose `.bin` file) | Play a group recording. Compact archives have capacity for 8 or 48 people per frame. A matching `tracks.bin` beside `frames.bin` lets you follow individuals by ID. |

Recordings, characters, and source cameras load in the background during live playback. Each performer joins at the current graph time when its assets are ready. Image and movie exports wait for the assets used by the requested frame.

Playback follows graph time. Use **Loop** and **Playback Rate** on Motion Data, or connect a time source in seconds to **Time** for scrubbing or synchronization. A connected **Time** sets the playback position directly.

Open **Motion Data → Settings → Show Analysis** to inspect the frame the node is sending. **Copy Frame Summary** copies the displayed frame index, recording time, and pose details. A tracked recording shows each person's track ID, confidence, and detection match. A capture without tracks shows detections for that frame. A Creator BVH take shows its posed joint count.

For a tracked recording, enable **Log Track Changes** to see when a track appears, disappears, loses a detection match, or regains one. In macOS Console, start streaming and filter by subsystem `com.jvclabs.FabricPerformer` and category `Motion Data`. Logging compares consecutive recording frames in playback order. It continues with Settings closed and starts off when the graph is reopened.

### Face Controls

For a capture recorded with **Capture Face** enabled in MessCharacterCreator, keep `face-track.plist` beside its original `frames.bin`. Motion Data reads the recorded jaw opening and independent left and right blinks. Connect **Motion Frame** directly to **Performer** or **Performer Stage** for playback at recorded strength, or insert **Face Controls** from **Utility** to adjust it.

**Jaw Strength** scales mouth opening. **Blink Strength** scales each eyelid's own measurement, preserving winks. Both start at **1×** and accept **0×–3×**. At **0×** that channel returns to the model's resting expression. The result stops at the fully authored expression. Both inlets can be published or driven by other Fabric nodes, including while paused.

The face stays with its matched body when the stage sorts, filters, or casts people. Frames without a matched face use the resting expression. The plug-in supplies the three Faceunits 01 targets for **Default Human** and mapped characters using its HM08 body topology and UV layout, including **Otis**. Other body topologies play skeletal motion. The targets are by [Mika Suominen](https://www.makehumancommunity.org/assets/assetpacks/faceunits01.html), distributed under [CC0](https://creativecommons.org/publicdomain/zero/1.0/).

### Performer

For one character, connect **Motion Data → Motion Frame** to **Performer → Motion Frame**. Add a light for the character’s materials and choose a camera for the shot. Performer starts with Default Human. Its **Settings** lets you select another character or open a compact v3 capture directly. Use Motion Data for BVH clips.

Performer accepts mapped MessCharacterCreator Human USDZs, including exports containing only visible skinned parts, such as Rebecca’s skeleton and wings. A character file can be up to 512 MiB, with up to 250,000 vertices per mesh and 1,500,000 triangle indices per mesh part. Default Human uses the MakeHuman Community’s MPFB base mesh and GameEngine rig. [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/)

### Performer Stage

One **Performer Stage** places the cast in a shared capture space. Connect **Motion Data → Motion Frame** once and choose the source camera once for the whole stage.

1. Connect a Performer's **Character** output to **Character 1**. Turn off **Visible** on the source Performer so only the stage draws the model.
2. Open **Performer Stage → Settings → Cast**. Beside the character, choose **Pick from Preview** and click the dancer’s pose. The picker shows the whole recorded cast, including people the Stage currently ignores. Scrub the preview to a moment where the dancer is easy to recognize. The graph keeps its playback time. Choose **Add Performer** to cast another character.
3. Leave **Unassigned Tracks** on **Ignore** for just the named cast. Choose **Use Default Character** and connect **Default Character** to dress the remaining people. For a recording without track IDs, or a BVH take, use the default character alone.

The picker follows persistent tracks from the recording’s matching `tracks.bin`. It stores the choice in the existing **Track ID** inlet, which you can still publish or drive from the graph. **Visible performers** lists overlapping poses. **Clear Assignment** releases a dancer for another character. The preview has its own timeline when **Motion Data** feeds the Stage directly or through **Face Controls**. Other tracked frame sources follow the graph’s current frame. A recording without persistent tracks can use **Default Character**.

**Confidence** filters CoMotion detections. **Maximum Bodies** applies across the stage, giving assigned dancers priority over extras. To change a dancer’s model during playback, route character outputs through a Fabric **Switch** set to **Virtual**, then connect its output to the dancer's character inlet. Connect it to **Default Character** to switch the whole unassigned group.

### Performer Stage Camera

| Shot | Wiring and settings |
| --- | --- |
| CoMotion capture framing | Connect **Performer Stage → Camera Transform** and **Motion Data → Source Size** to the matching inlets on **Performer Stage Camera**. |
| Camera from a MessCharacterCreator MOCAP SCENE USDZ | In **Performer Stage → Settings → Choose Source Camera USDZ…**, select the scene exported for this recording. Connect the stage’s **Camera Transform** and **Camera Lens** to the camera. Fabric uses the exported placement, field of view, and clipping range. |
| BVH take | Connect the stage’s **Camera Lens** to **Performer Stage Camera**. **Auto** or **Frame All** holds a fixed shot covering the whole path. **Follow Character** follows the pelvis. Both modes use the active default character’s bounds. |

### Character Inspector

Insert **Character Inspector** between a Performer’s **Character** output and a stage slot. With the graph running, **Performer → Settings → Add Character Inspector** wires it into a single direct stage connection. You can also add the inspector from **Utility** and wire it yourself.

In the inspector’s **Settings**, select a mesh or material to expose a visibility inlet. **Group Nerves** exposes one toggle for the whole nervous system on models that contain it. Under **Material Regions**, expand a mesh and select a region such as **Face**. Connect a Fabric material to the resulting **Face Material** inlet to change just those triangles. Each assignment can have its own inspector, including assignments that share the same USDZ.

## Example scenes

### Scenes with assets included

| Scene | Try it |
| --- | --- |
| [Character sample](FabricScenes/Character-sample.fabric) | Play Default Human against the included CoMotion archive, then select another character. |
| [Character Switching](FabricScenes/Character%20Switching/Character%20Switching.fabric) | Switch two models on one recording. In **Published**, **Camera View** selects a following or fixed camera. |
| [Character Inspector](FabricScenes/Character%20Inspector.fabric) | Set **Character Index** to `1` for the inspected model. Toggle **Gun Visible** or change **Body Color**. Select `0` for the authored model. |

### Scenes that use your local exports

The following graphs are included in [FabricScenes](FabricScenes). Place the named assets beside the graph or in the indicated subfolder. For the two BLACKPINK examples, the camera file is `BLACKPINK - 'How You Like That' DANCE PERFORMANCE VIDEO 04 - Mocap Scene.usdz`.

#### Face Capture Strength sample

[Face Capture Strength](FabricScenes/Face%20Capture%20Strength.fabric) loops seconds **6–11** of the supplied face capture on Default Human. In **Published**, try **Jaw Strength** at **1.5** and **Blink Strength** at **1**, or pause and move one slider. The stage uses the camera from the matching Mocap Scene USDZ.

Place the original `frames.bin`, `face-track.plist`, and `Right Wing Watch - Kenneth Copeland healed viewers of the coronavirus through 02 - Mocap Scene.usdz` in `Face Capture Assets/` beside the graph. To try your own recording, choose it on Motion Data and select its matching source camera in Performer Stage Settings.

#### BLACKPINK Tracked Duet sample

[BLACKPINK Tracked Duet](FabricScenes/BLACKPINK%20Tracked%20Duet.fabric) loops 16 seconds starting 72 seconds into the recording. On one stage, teal Otis follows track **9** and winged Rebecca follows track **19**, even when the dancers change order in the pose data. Pause and change **Rebecca Track ID** to **14** in **Published** to see the same model take another dancer’s pose.

Place the matching `frames.bin` and `tracks.bin`, `Otis.usdz`, `Rebecca 01.usdz`, and the camera USDZ in `Tracked Duet Assets/`.

#### Otis BVH Playback sample

[Otis BVH Playback](FabricScenes/Otis%20BVH%20Playback.fabric) shows the take’s root travel through a fixed orthographic camera. Place `Otis.usdz` and `Motion Clip Session 19.bvh` beside the graph. **Full Turn (seconds)** starts at zero so you can see the facing direction from the take.

#### Otis Region Map sample

[Otis Region Map](FabricScenes/Otis%20Region%20Map.fabric) assigns a different material to each of Otis’s 22 body regions. Open **Region Map** to see the named materials wired to the inspector. **Color Cycle (seconds)** controls the palette and **Full Turn (seconds)** controls the rotation. Place `Otis.usdz` beside the graph.

#### New Features sample

[New Features](FabricScenes/New%20Features.fabric) switches the whole group between Estella and Estella2 every 600 rendered frames. Change **Frames per Character** to adjust that interval or **Face Color** to recolor Estella’s faces. Place `frames.bin`, `Estella.usdz`, `Estella2.usdz`, and the camera USDZ in `New Features Assets/`.

#### Nerves Visibility sample

[Nerves Visibility](FabricScenes/Nerves%20Visibility.fabric) exposes **Nerves Visible** and **Skeleton Visible** as separate published controls. Place `Estella2.usdz` beside the graph. It uses the shared Coup Aerobic recording.

### Asset paths

Keep a scene and its asset folders together when moving them. With **Store Absolute Path** off, the plug-in saves relative references to assets inside the scene directory. Assets elsewhere use absolute paths. Enable **Store Absolute Path** to keep pointing to a fixed location when you move the scene.

## Build and install

The plug-in targets Apple silicon and macOS 15.6 or newer. Building requires Xcode with a Swift 6.2 or newer toolchain and read access to the private MessUSDZImportKit and CMCaptureKit packages. The [JVC Fabric Plug-ins workspace](https://github.com/jvcleave/JVC_FABRIC_PLUGINS#clone-and-build) pins compatible revisions and builds Fabric Editor with the plug-ins embedded.

Fabric Performer uses the workspace Fabric fork’s `GraphExecutionInfo.isExporting` API. To build Fabric Performer on its own, keep the compatible `Fabric/` and `FabricPerformer/` checkouts beside each other, or pass `FABRIC_SOURCE_ROOT` to `xcodebuild` as a build setting. Run this command from the plug-in repository root.

```sh
xcodebuild \
  -project FabricPerformer/FabricPerformer.xcodeproj \
  -scheme FabricPerformer \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

The standalone build installs an ad-hoc signed bundle at `~/Library/Application Support/Fabric/Plugins/FabricPerformer.fabricplugin`. The bundle identifier is `com.jvclabs.FabricPerformer`. Build Fabric Editor in the same configuration and restart it to discover the plug-in.

### Tests

Run the core package tests from the plug-in repository root. They cover compact archives, BVH clips, retargeting, capture framing, and the included Coup Aerobic recording.

```sh
swift test --package-path PerformerCore
```
