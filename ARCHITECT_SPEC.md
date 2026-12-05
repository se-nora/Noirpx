# Architecture Spec: iOS Simulator Build Fixes

## Goal
Fix 4 compile errors in iOS-only code and add iOS Simulator build to routine checks.

## File Changes

### 1. AppleHost/InputMetalView_iOS.swift - Fix init(frame:) at line 44

**Current code (line 43-46):**
```swift
init(frame frameRect: CGRect) {
    super.init(frame: frameRect)
    isAccessibilityElement = false
}
```

**Fixed code:**
```swift
init(frame frameRect: CGRect) {
    super.init(frame: frameRect, device: MTLCreateSystemDefaultDevice())
    isAccessibilityElement = false
}
```

### 2. AppleHost/InputMetalView_iOS.swift - Fix InputMetalView() call at line 227

**Current code (line 225-228):**
```swift
extension MetalSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> InputMetalView {
        let view = InputMetalView()
```

**Fixed code:**
```swift
extension MetalSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> InputMetalView {
        let view = InputMetalView(frame: .zero)
```

### 3. AppleHost/InputMetalView_iOS.swift - Fix cameraCenter assignment at line 266

**Current code (line 266):**
```swift
view.cameraCenter = gameModel.character?.cameraCenter
```

**Fixed code:**
```swift
view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
```

### 4. AppleHost/ChunkAtlas.swift - Fix makePurgeableState at line 91

**Current code (line 88-95):**
```swift
func evict(position: ChunkPosition) {
    if let texture = textures.removeValue(forKey: position) {
        #if os(iOS)
        _ = texture.makePurgeableState(.volatile)
        #endif
    }
    pixelBuffers.removeValue(forKey: position)
}
```

**Fixed code:**
```swift
func evict(position: ChunkPosition) {
    if let texture = textures.removeValue(forKey: position) {
        #if os(iOS)
        _ = texture.setPurgeableState(.volatile)
        #endif
    }
    pixelBuffers.removeValue(forKey: position)
}
```

### 5. scripts/checks.sh - Add iOS Simulator build check

**Location**: Add after macOS build check, before tests.

**Change**: Add iOS Simulator build command to the verification steps.

```bash
# iOS Simulator build check
echo "Building for iOS Simulator..."
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination 'generic/platform=iOS Simulator' -configuration Debug build -quiet || exit 1
```

## Type Signatures
No new types. All fixes use existing types:
- `MTLCreateSystemDefaultDevice()` returns `MTLDevice?`
- `CellPosition(x: Int, y: Int)` - existing struct
- `MTLTexture.setPurgeableState(_:)` - existing method returning `MTLPurgeableState`

## Verification Commands

1. **iOS Simulator build**:
   ```bash
   xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination 'generic/platform=iOS Simulator' -configuration Debug build
   ```

2. **macOS Debug build**:
   ```bash
   xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS,arch=arm64' -configuration Debug build
   ```

3. **Swift tests (release)**:
   ```bash
   swift test --parallel -c release --scratch-path .build
   ```

4. **Full checks script**:
   ```bash
   scripts/checks.sh /Users/nora/Noirpx-worktrees/ios-simulator-build-broken --quick
   ```

## Constraints
- Do not change macOS code paths
- Do not change simulation core
- Keep iOS behavior as designed
- Do not touch MARKETING_VERSION

## Invariants Preserved
- Fixed-tick simulation semantics
- Seeded reproducibility
- UI/Metal/clock-independent simulation core
