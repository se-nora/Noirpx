# Technical Spec: Fix iOS Simulator Build Compile Errors

## File Changes

### 1. AppleHost/InputMetalView_iOS.swift — Fix MTKView designated initializer (line 44)

**oldString:**
```swift
    init(frame frameRect: CGRect) {
        super.init(frame: frameRect)
        isAccessibilityElement = false
    }
```

**newString:**
```swift
    init(frame frameRect: CGRect) {
        super.init(frame: frameRect, device: MTLCreateSystemDefaultDevice())
        isAccessibilityElement = false
    }
```

---

### 2. AppleHost/InputMetalView_iOS.swift — Provide frame argument in makeUIView (line 227)

**oldString:**
```swift
    func makeUIView(context: Context) -> InputMetalView {
        let view = InputMetalView()
```

**newString:**
```swift
    func makeUIView(context: Context) -> InputMetalView {
        let view = InputMetalView(frame: .zero)
```

---

### 3. AppleHost/InputMetalView_iOS.swift — Handle optional cameraCenter (line 266)

**oldString:**
```swift
        view.cameraCenter = gameModel.character?.cameraCenter
```

**newString:**
```swift
        view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
```

---

### 4. AppleHost/ChunkAtlas.swift — Fix purgeable state API (line 91)

**oldString:**
```swift
            #if os(iOS)
            _ = texture.makePurgeableState(.volatile)
            #endif
```

**newString:**
```swift
            #if os(iOS)
            _ = texture.setPurgeableState(.volatile)
            #endif
```

---

### 5. scripts/checks.sh — Add iOS Simulator build to --quick mode

**oldString:**
```sh
  --quick)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
```

**newString:**
```sh
  --quick)
    run_step "swift test" swift test --parallel -c release --scratch-path "$SCRATCH"
    run_step "xcodebuild iOS Simulator Debug" \
        xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
        -configuration Debug -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
    run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only
    run_step "simcore-layout" sh scripts/simcore-layout.sh
    run_step "edit-convention" sh scripts/edit-convention-check.sh
    ;;
```

---

## Type Signatures

No new or changed type signatures. All fixes use existing types:
- `MTLCreateSystemDefaultDevice()` returns `MTLDevice?` (MTKView's designated initializer accepts optional device)
- `CGRect.zero` is `CGRect`
- `CellPosition(x: 0, y: 0)` is `CellPosition`
- `MTLTexture.setPurgeableState(_:)` takes `MTLPurgeableState`

---

## Verification Commands

Run in the worktree root (`/Users/nora/Noirpx-worktrees/ios-simulator-build-broken`):

```sh
# 1. Quick syntax check (SwiftPM)
swift build --scratch-path .build

# 2. Run the updated checks script with --quick (now includes iOS Simulator build)
sh scripts/checks.sh "$(pwd)" --quick

# 3. Explicit iOS Simulator build verification
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath DerivedData/ios-simulator CODE_SIGNING_ALLOWED=NO build
```

All four compile errors must pass (no errors, warnings acceptable). The `--quick` mode now validates iOS Simulator build on every routine check.