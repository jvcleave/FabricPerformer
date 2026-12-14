# Fabric Performer

Play MessCharacterCreator exports in [Fabric](https://github.com/Fabric-Project/Fabric)

[⬇️ MessCharacterCreator DMG](https://github.com/jvcleave/MessCharacterCreatorApp/releases/download/1.0-RC/MessCharacterCreator-1.0-6997671-arm64.dmg)

## Example scenes

The [FabricScenes](FabricScenes) folder contains all nine examples and their assets. When packaging the examples, copy the entire folder. Scenes use relative paths, and Performer looks for track and face data beside each motion recording.

#### Performer sample

Play the included motion capture recording on Default Human

![Default Human playing the included motion capture recording beside the Performer and Performer Stage Camera nodes in Fabric Editor](Documentation/Screenshots/performer-sample.png)

#### Performer Switching sample

Switch between Otis and Estella2 on the same recording. In **Published**, **Frames per Performer** sets the switching interval and **Camera View** selects a following or fixed camera.

![Performer Switching in Fabric Editor with Estella2 on stage and the switch set to 30 frames](Documentation/Screenshots/performer-switching.png)

#### Performer Inspector sample

Demos how to enable/disable model features in real time

![Performer Inspector in Fabric Editor showing Estella2 with the body hidden and the skeleton and nerves visible](Documentation/Screenshots/performer-inspector.png)

#### Otis Region Map sample

Characters exported from creator have an extensive body region map that allows you to re-target areas for your own materials.
**Region Map** is a subgraph containing the 22 named materials wired to the inspector. 

![Color-coded body regions on Otis in Fabric Editor, with the Region Map graph and published Color Cycle and Full Turn controls visible](Documentation/Screenshots/otis-region-map.png)

#### Nerves Visibility sample

Nerves Visibility exposes **Nerves Visible** and **Skeleton Visible** 

![Nerves Visibility in Fabric Editor with Estella2’s skeleton and nerves visible and both published toggles enabled](Documentation/Screenshots/nerves-visibility.png)

#### Face Capture Strength sample

Plays a scene where Face Capture was exported from MOTION CAPTURE SESSION in Character Creator

You can tweak **Jaw Strength** and **Blink Strength** 

![Face Capture Strength in Fabric Editor with Default Human and the published Jaw Strength and Blink Strength sliders](Documentation/Screenshots/face-capture-strength.png)

#### BLACKPINK Tracked Duet sample

Demos Motion capture processed with the Tracking Enabled option.

Tracking enables you to follow and map performers through a capture. 

![Fabric Editor showing the Duet Stage graph over winged Rebecca and teal Otis, with both published track IDs visible](Documentation/Screenshots/blackpink-tracked-duet.png)

#### Otis BVH Playback sample

Demos BVH playback exported from Character Creator's MOTION CLIP SESSION. Multiple clips were mixed and blended 

![Otis mid-stride during BVH playback in Fabric Editor, with the published Full Turn setting at zero](Documentation/Screenshots/otis-bvh-playback.png)

#### New Features sample

Demos a large mocap capture starting with 4 people into a large group. The demo switches the whole group between 2 Models model every 600 rendered frames. Change **Frames per Performer** to adjust that interval or **Face Color** to recolor Estella’s faces.

![Fabric Editor showing the Performer Switch and Performer Stage graph over four dancers, with the published controls visible](Documentation/Screenshots/new-features.png)



## Node summary

| Node                   | Purpose                                                                                                             |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Motion Data            | Loads motion capture from a compact v3 recording or Creator BVH take and shares the current frame with other nodes. |
| Face Controls          | Adjusts recorded jaw opening and blinks before the motion reaches a performer.                                      |
| Performer              | Animates a mapped USDZ model from motion capture and makes the model available to an inspector or stage.            |
| Performer Inspector    | Controls mesh visibility and assigns materials to selected regions of a performer’s model.                          |
| Performer Stage        | Poses performers in a shared capture space and assigns models to individual recorded tracks.                        |
| Performer Stage Camera | Recreates the capture view or frames a BVH take with a fixed or following shot.                                     |



## Node reference

### Motion Data

Loads motion capture from a .bin MOCAP DATA export from  Creator or Creator BVH take to feed the animation per frame

**Motion Data ports**

Reads a recording and sends the selected frame to any connected Performer or Performer Stage.

| Port            | Direction | Fabric type                    | Default or requirement      | Description                                                                                                |
| --------------- | --------- | ------------------------------ | --------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `Time`          | Input     | `Float`                        | Graph time when unconnected | Selects an archive frame by time in seconds. A connection sets the playback time directly.                 |
| `Loop`          | Input     | `Bool`                         | `true`                      | Wraps playback. Turn it off to hold the first or last frame outside the archive's range.                   |
| `Playback Rate` | Input     | `Float`                        | `1`                         | Multiplies graph-time playback when `Time` is unconnected. Negative values play in reverse.                |
| `Motion Frame`  | Output    | `Dictionary of Array of Float` | —                           | Carries a detection frame from a compact v3 recording or a Creator BVH joint pose and its motion metadata. |
| `Source Size`   | Output    | `Vector 2`                     | —                           | Source image width and height for compact v3 recordings. Empty for BVH.                                    |

For a mocap bin with a matching track file, the **Motion Frame** dictionary includes `trackingVersion` with value `[1]`. Each `track:<decimal ID>` key maps to a two-element array containing the zero-based pose index in this frame and a detection-match flag (0 or 1). The key preserves the full 64-bit track ID.

When a compact frame has a matched recorded face, `faceSample` contains the zero-based pose index, jaw opening, left blink, and right blink. The three weights range from 0 to 1. A frame without a paired face omits the field.

### Face Controls

Adjusts jaw and eyelid motion before passing the frame to a Performer or Performer Stage.

**Face Controls ports**

| Port             | Direction | Default or requirement | Description                                                                                                                       |
| ---------------- | --------- | ---------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `Motion Frame`   | Input     | Connect Motion Data    | Accepts the full motion frame.                                                                                                    |
| `Jaw Strength`   | Input     | `1` (range `0...3`)    | Multiplies the recorded jaw weight.                                                                                               |
| `Blink Strength` | Input     | `1` (range `0...3`)    | Multiplies each recorded eyelid weight independently.                                                                             |
| `Motion Frame`   | Output    | —                      | Carries the same poses, identity, and timing, with adjusted facial weights clamped to 0–1. Body-only and BVH frames pass through. |

### Performer

Puts the character on the screen publishes its model reference and playback information.

**Performer ports**

| Port              | Direction | Fabric type                    | Default or requirement                 | Description                                                                      |
| ----------------- | --------- | ------------------------------ | -------------------------------------- | -------------------------------------------------------------------------------- |
| `Performer`       | Output    | `String`                       | Bundled Default Human or selected USDZ | Supplies the model reference to Performer Inspector or Performer Stage.          |
| `Motion Frame`    | Input     | `Dictionary of Array of Float` | Optional                               | Receives a shared frame from Motion Data and uses it as the motion source.       |
| `Time`            | Input     | `Float`                        | Graph time when unconnected            | Selects a local archive frame by time in seconds.                                |
| `Loop`            | Input     | `Bool`                         | `true`                                 | Wraps local archive playback. Turn it off to hold the endpoint poses.            |
| `Playback Rate`   | Input     | `Float`                        | `1`                                    | Multiplies graph-time playback for the local archive when `Time` is unconnected. |
| `Confidence`      | Input     | `Float`                        | `0.2` (range `0.05...1`)               | Filters detections by confidence.                                                |
| `Maximum Bodies`  | Input     | `Int`                          | `1` (range `1...48`)                   | Limits the performer instances to the highest-confidence detections.             |
| `Visible`         | Input     | `Bool`                         | `true`                                 | Shows or hides the performer and all its instances.                              |
| `Render Order`    | Input     | `Int`                          | `0`                                    | Inherited Fabric input, reserved on this node.                                   |
| `Position`        | Input     | `Vector 3`                     | `(0, 0, 0)`                            | Places the performer in world units.                                             |
| `Scale`           | Input     | `Vector 3`                     | `(1, 1, 1)`                            | Scales the performer along each axis.                                            |
| `Orientation`     | Input     | `Vector 4`                     | `(0, 0, 0, 1)`                         | Orients the performer using an `(x, y, z, w)` quaternion.                        |
| `Detected Bodies` | Output    | `Int`                          | —                                      | Number of detections in the current motion frame before filtering.               |
| `Output Bodies`   | Output    | `Int`                          | —                                      | Number of detections used to pose performer instances.                           |
| `Current Frame`   | Output    | `Int`                          | —                                      | Zero-based index of the selected motion frame.                                   |
| `Frame Rate`      | Output    | `Float`                        | —                                      | Encoded frame rate of the active motion source.                                  |
| `Frame Count`     | Output    | `Int`                          | —                                      | Total frame count of the active motion source.                                   |
| `Duration`        | Output    | `Float`                        | —                                      | Duration of the active motion source in seconds.                                 |
| `Frame Available` | Output    | `Bool`                         | —                                      | True when `Output Bodies` is greater than zero.                                  |
| `Source Size`     | Output    | `Vector 2`                     | —                                      | Encoded source width and height. Connect it to Performer Stage Camera.           |

### Performer Inspector ports

Use to show/hide parts and re-map materials. Exposes visibility and material inputs for the connected performer. Choose which inputs appear in Settings.

| Port                          | Direction | Fabric type | Default or requirement                                   | Description                                                                                                                              |
| ----------------------------- | --------- | ----------- | -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `Performer`                   | Input     | `Virtual`   | Connect a Performer output                               | Accepts a USDZ file reference from an asset or the result of another inspector.                                                          |
| `<Mesh> Visible`              | Input     | `Bool`      | `true` (expose in Settings)                              | Controls every surface on the selected mesh.                                                                                             |
| `Nerves Visible`              | Input     | `Bool`      | `true` (expose in Settings)                              | Controls the meshes under the selected USD Nerves group.                                                                                 |
| `<Material> Material Visible` | Input     | `Bool`      | `true` (expose in Settings)                              | Controls every surface bound to the selected USD material. A surface draws when its group, mesh and material are all visible.            |
| `<Material> Material`         | Input     | `Material`  | Expose in Settings, then wire a Fabric material          | Replaces the material on every surface bound to the selected USD material. An empty inlet uses the incoming performer's material choice. |
| `<Region> Material`           | Input     | `Material`  | Expose a region in Settings, then wire a Fabric material | Replaces the material on the selected region’s triangles. The scene identifies the region by mesh path and stable region ID.             |
| `Performer`                   | Output    | `Virtual`   | —                                                        | Sends the USDZ reference and its overrides to Performer Stage or another inspector.                                                      |

### Performer Stage ports

USD imports can carry a source camera that replicates the camera that captured the footage. The Performer stage is basically a container for the captured scene and allows you to move it like a transformable object. You can assign a default character or choose to ignore them. You can filter by confidence that it was a character as well as limit the number of bodies you want to show.

Since internal tracking ids may change over time you can use the picker to assign performers to ids over time.

<img width="813" height="548" alt="Untitled 3" src="https://github.com/user-attachments/assets/8c10d2f3-b3e2-492b-9b24-ae651d3295c6" />

| Port                | Direction | Fabric type                    | Default or requirement                | Description                                                                                                                                                                                                         |
| ------------------- | --------- | ------------------------------ | ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Performer N`       | Input     | `Virtual`                      | One assignment initially              | USDZ reference or inspector output for performer N. Add another pair in Stage Settings.                                                                                                                             |
| `Track ID N`        | Input     | `String`                       | Empty                                 | Select a dancer in Stage Settings with **Pick from Preview**, enter a decimal track ID from the recording, or connect a controller. Blank leaves the assignment unused.                                             |
| `Unassigned Tracks` | Input     | `String`                       | `Ignore`                              | Choose `Ignore` or `Use Default Performer` for detections outside the named cast.                                                                                                                                   |
| `Default Performer` | Input     | `Virtual`                      | Optional                              | Model for remaining tracks, untracked captures and BVH when `Use Default Performer` is selected.                                                                                                                    |
| `Motion Frame`      | Input     | `Dictionary of Array of Float` | Connect Motion Data                   | Supplies the detections and poses for the cast.                                                                                                                                                                     |
| `Camera Distance`   | Input     | `Float`                        | `0` (nonnegative)                     | Sets the distance from the capture eye to the view pivot in scene units.                                                                                                                                            |
| `Draw Bounding Box` | Input     | `Bool`                         | `false`                               | Draws the posed bounds of the visible performer meshes.                                                                                                                                                             |
| `Confidence`        | Input     | `Float`                        | `0.2` (range `0.05...1`)              | Filters detections from the incoming frame by confidence.                                                                                                                                                           |
| `Maximum Bodies`    | Input     | `Int`                          | `48` (range `1...48`)                 | Stage-wide cap. Assigned tracks take priority, then confidence ranks people within each group.                                                                                                                      |
| `Visible`           | Input     | `Bool`                         | `true`                                | Shows or hides the view in the scene.                                                                                                                                                                               |
| `Render Order`      | Input     | `Int`                          | `0`                                   | Inherited Fabric input, reserved on this node.                                                                                                                                                                      |
| `Position`          | Input     | `Vector 3`                     | `(0, 0, 0)`                           | Places the view pivot in world units.                                                                                                                                                                               |
| `Scale`             | Input     | `Vector 3`                     | `(1, 1, 1)`                           | Scales the view along each axis. Each factor must be positive.                                                                                                                                                      |
| `Orientation`       | Input     | `Vector 4`                     | `(0, 0, 0, 1)`                        | Orients the view using an `(x, y, z, w)` quaternion.                                                                                                                                                                |
| `Camera Lens`       | Output    | `Dictionary of Float`          | Authored capture camera or a BVH take | Sends vertical field of view in degrees, aperture aspect ratio, near and far clipping distances in meters, and source pixel width and height for the capture camera, or world-space path and follow bounds for BVH. |
| `Camera Transform`  | Output    | `Transform`                    | —                                     | World transform of the capture eye. Connect it to Performer Stage Camera to follow the view.                                                                                                                        |

### Performer Stage Camera ports

Frames the stage using the source camera or the bounds of a BVH take.

| Port               | Direction | Fabric type           | Default or requirement | Description                                                                                                                                                                   |
| ------------------ | --------- | --------------------- | ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Framing`          | Input     | `String`              | `Auto`                 | For BVH, choose **Frame All** or **Follow Performer**. Compact v3 recordings use capture framing.                                                                             |
| `Camera Lens`      | Input     | `Dictionary of Float` | Optional               | Uses the stage’s authored capture lens or BVH framing bounds.                                                                                                                 |
| `Camera Transform` | Input     | `Transform`           | Optional               | Sets the camera's world transform from Performer Stage. For compact v3 recordings, an empty inlet uses the camera's local pose. BVH framing uses the bounds from Camera Lens. |
| `Source Size`      | Input     | `Vector 2`            | `(1920, 1080)`         | Encoded source width and height used to calculate the field of view.                                                                                                          |
| `Orientation`      | Input     | `Vector 4`            | `(0, 0, 0, 1)`         | Local camera orientation as an `(x, y, z, w)` quaternion.                                                                                                                     |
| `Scale`            | Input     | `Vector 3`            | `(1, 1, 1)`            | Local camera scale along each axis.                                                                                                                                           |
| `Position`         | Input     | `Vector 3`            | `(0, 0, 0)`            | Local camera position in world units.                                                                                                                                         |
| `Visible`          | Input     | `Bool`                | `true`                 | Sets the camera object's visibility flag. Fabric selects the active camera by scene order.                                                                                    |
| `Render Order`     | Input     | `Int`                 | `0`                    | Inherited Fabric input, reserved on this node.                                                                                                                                |

## wtf why `MessUSDZImportKit`?

Apple’s Model I/O can import a USDZ skeleton and expose its joint paths, bind transforms, and rest transforms. Its public skeleton API lacks access to the USD `customData` dictionary where MessCharacterCreator stores the mapping from mocap data to those joints. `MessUSDZImportKit` uses Model I/O for geometry and OpenUSD to read that authored mapping directly. [Apple’s skeleton API](https://developer.apple.com/documentation/modelio/mdlskeleton) · [OpenUSD custom data](https://openusd.org/release/api/class_usd_object.html)

Performer uses `MessUSDZImportKit` to read a model’s joint map, rest pose, and skin weights from its USDZ. The joint map tells Performer which bone to move for each joint in the mocap data. The skin weights tell it how the mesh follows those bones. That’s how Otis and Estella2 can play the same recording, each using its own rig.

Performer Inspector uses the mesh, material, and region names from the USDZ, along with the triangles that belong to each region. For example, you can change Otis’s **Face** material and keep the rest of his body as authored. When you choose a Mocap Scene USDZ on Performer Stage, the kit also reads the source camera’s placement and lens so the stage can reproduce the recorded framing.

## Build and install

This source targets [Fabric 1.0 Beta 2](https://github.com/Fabric-Project/Fabric/releases/tag/Releases/Beta-2) (`aa9be37f`, Satin `77dbff5a`). Its node overrides require the new `registerPorts()` API.

Use a source-built Editor with the same Debug or Release configuration as the plug-in. The signed Beta 2 download rejects these local bundles during macOS library validation.

### Prepare a source download

Extract the ZIP and keep its sample assets together. With Xcode selected,
run these commands once from the directory **containing** the extracted folder.
If you already have a prepared Beta 2 checkout named `Fabric` there, skip this step.

```sh
git clone --branch Releases/Beta-2 --recurse-submodules https://github.com/Fabric-Project/Fabric.git Fabric
(
  cd Fabric
  git submodule update --init --checkout -- Fabric-Samples
  bash scripts/build-syphon-xcframework.sh
  printf 'MACOSX_DEPLOYMENT_TARGET = 15.0\nCODE_SIGNING_ALLOWED = NO\n' > Hap.local.xcconfig
  XCODE_XCCONFIG_FILE="$PWD/Hap.local.xcconfig" bash scripts/build-hapinavfoundation-xcframework.sh
  cp Fabric.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved Package.resolved
  xcrun swift build --build-system native --configuration debug
)
```

The local settings apply only to the Hap dependency, which otherwise requests
its original developer’s signing certificate. To run the plug-in, build the
Fabric Editor scheme from that checkout in Debug using local signing with
Hardened Runtime disabled for the development target. Quit the Editor before
installing the plug-in and restart it afterward.

### Build the plug-in

Run the following commands inside the extracted plug-in folder. The build
replaces any existing development bundle of the same name, so back it up first.

The plug-in targets Apple silicon and macOS 15.6 or newer. Building requires Xcode with a Swift 6.2 or newer toolchain. Xcode fetches [MessUSDZImportKit](https://github.com/jvcleave/MessUSDZImportKIt) and [MocapData 1.0.0](https://github.com/jvcleave/MocapData/releases/tag/1.0.0) from their public repositories.

For live playback, build the plug-in against the same Fabric revision as your Editor. Keep the `Fabric/` and `FabricPerformer/` checkouts beside each other, or pass the path to your Fabric checkout as `FABRIC_SOURCE_ROOT` to `xcodebuild`. Run this command from the plug-in repository root.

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
