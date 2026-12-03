enum MaterialVelocityResolver {
    private static let accelerationQ8: Int32 = 128

    static func resolve(
        material: Material,
        source: CellPosition,
        velocity: MaterialMotionState,
        destinations: [CellPosition],
        fallbackAction: () -> MaterialAction,
        direction: Int,
        maximumY: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        verticalMaterialAt: (Int) -> Material?,
        moved: MovedTracker,
        thermal: (CellPosition) -> ThermalCellState,
        rng: () -> Bool
    ) -> MaterialAction {
        let gravity: Int32
        let terminal: Int32
        let maxSteps: Int
        switch material {
        case .sand:
            gravity = -accelerationQ8
            terminal = -512
            maxSteps = 2
        case .water:
            gravity = -accelerationQ8
            terminal = -768
            maxSteps = 3
        case .steam:
            gravity = accelerationQ8
            terminal = 1024
            maxSteps = 4
        default:
            return fallbackAction()
        }

        var velocityY = velocity.velocityYQ8 + gravity
        velocityY = material == .steam ? min(velocityY, terminal) : max(velocityY, terminal)
        let accumulated = velocityY + velocity.travelRemainderQ8
        let wholeSteps = accumulated / 256
        let remainder = accumulated % 256
        let stepDirection = gravity > 0 ? 1 : -1
        let requestedSteps = min(abs(Int(wholeSteps)), maxSteps)

        if material == .steam {
            var state = thermal(source)
            if state.heat > 0 { state.heat -= 1 }
            if state.heat < SteamBehavior.condensationThreshold {
                return MaterialAction(
                    writes: [(source, .water)],
                    moved: [source],
                    thermalWrites: [(source, .zero)],
                    motionWrites: [(source, .zero)]
                )
            }
            if requestedSteps > 0 {
                var lastClear: CellPosition?
                for step in 1...requestedSteps {
                    let target = CellPosition(x: source.x, y: source.y + step * stepDirection)
                    guard verticalMaterialAt(step * stepDirection) == .empty else {
                        if let lastClear {
                            return verticalAction(
                                source: source, destination: lastClear,
                                direction: stepDirection, stepCount: step - 1,
                                material: .steam, motion: .zero, thermalState: state
                            )
                        }
                        return steamFallback(
                            source: source, state: state, destinations: destinations,
                            direction: direction, maximumY: maximumY, canVisit: canVisit,
                            materialAt: materialAt, moved: moved, thermal: thermal, rng: rng,
                            motionAfterBlock: .zero
                        )
                    }
                    lastClear = target
                }
                if let lastClear {
                    return verticalAction(
                        source: source, destination: lastClear,
                        direction: stepDirection, stepCount: requestedSteps,
                        material: .steam,
                        motion: MaterialMotionState(velocityYQ8: velocityY, travelRemainderQ8: remainder),
                        thermalState: state
                    )
                }
            }
            let immediate = verticalMaterialAt(stepDirection)
            guard immediate == nil || immediate != .empty else {
                return MaterialAction(
                    thermalWrites: [(source, state)],
                    motionWrites: [(source, MaterialMotionState(velocityYQ8: velocityY, travelRemainderQ8: remainder))]
                )
            }
            return steamFallback(
                source: source, state: state, destinations: destinations,
                direction: direction, maximumY: maximumY, canVisit: canVisit,
                materialAt: materialAt, moved: moved, thermal: thermal, rng: rng,
                motionAfterBlock: .zero
            )
        }

        if requestedSteps > 0 {
            var lastClear: CellPosition?
            for step in 1...requestedSteps {
                let target = CellPosition(x: source.x, y: source.y + step * stepDirection)
                guard verticalMaterialAt(step * stepDirection) == .empty else {
                    if let lastClear {
                        return verticalAction(
                            source: source, destination: lastClear,
                            direction: stepDirection, stepCount: step - 1,
                            material: material,
                            motion: .zero, thermalState: thermal(source)
                        )
                    }
                    return blockedFallback(
                        source: source, material: material,
                        action: material == .sand
                            ? sandFallback(
                                source: source, direction: direction, maximumY: maximumY,
                                canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
                            )
                            : fallbackAction(),
                        motion: .zero, previousMotion: velocity
                    )
                }
                lastClear = target
            }
            if let lastClear {
                return verticalAction(
                    source: source, destination: lastClear,
                    direction: stepDirection, stepCount: requestedSteps,
                    material: material,
                    motion: MaterialMotionState(velocityYQ8: velocityY, travelRemainderQ8: remainder),
                    thermalState: thermal(source)
                )
            }
        }

        let immediate = verticalMaterialAt(stepDirection)
        guard immediate == nil || immediate != .empty else {
            return MaterialAction(
                motionWrites: [(source, MaterialMotionState(velocityYQ8: velocityY, travelRemainderQ8: remainder))]
            )
        }
        return blockedFallback(
            source: source, material: material,
            action: material == .sand
                ? sandFallback(
                    source: source, direction: direction, maximumY: maximumY,
                    canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
                )
                : fallbackAction(),
            motion: .zero, previousMotion: velocity
        )
    }

    private static func verticalAction(
        source: CellPosition,
        destination: CellPosition,
        direction: Int,
        stepCount: Int,
        material: Material,
        motion: MaterialMotionState,
        thermalState: ThermalCellState
    ) -> MaterialAction {
        MaterialAction(verticalMove: MaterialVerticalMove(
            source: source, destination: destination, direction: direction,
            stepCount: stepCount, material: material, motion: motion,
            thermalState: thermalState
        ))
    }

    private static func blockedFallback(
        source: CellPosition,
        material: Material,
        action: MaterialAction,
        motion: MaterialMotionState,
        previousMotion: MaterialMotionState
    ) -> MaterialAction {
        var result = action
        if previousMotion != motion {
            result.motionWrites.append((source, motion))
            if let actorDestination = action.writes.first(where: { $0.0 != source && $0.1 == material })?.0 {
                result.motionWrites.append((actorDestination, motion))
            }
        }
        return result
    }

    private static func sandFallback(
        source: CellPosition,
        direction: Int,
        maximumY: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        moved: MovedTracker,
        rng: () -> Bool
    ) -> MaterialAction {
        var pressure = 0
        for dy in 1...MovingBehavior.pressureMaxHeight {
            let above = CellPosition(x: source.x, y: source.y + dy)
            guard canVisit(above), materialAt(above) == .sand else { break }
            pressure += 1
            if pressure >= MovingBehavior.pressureThreshold { break }
        }

        let down = CellPosition(x: source.x, y: source.y - 1)
        if let action = sandAction(
            source: source, destination: down, direction: direction, maximumY: maximumY,
            canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
        ) { return action }
        if pressure >= MovingBehavior.pressureThreshold {
            let firstHorizontal = CellPosition(x: source.x + direction, y: source.y)
            if let action = sandAction(
                source: source, destination: firstHorizontal, direction: direction, maximumY: maximumY,
                canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
            ) { return action }
            let secondHorizontal = CellPosition(x: source.x - direction, y: source.y)
            if let action = sandAction(
                source: source, destination: secondHorizontal, direction: direction, maximumY: maximumY,
                canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
            ) { return action }
        }
        let firstDiagonal = CellPosition(x: source.x + direction, y: source.y - 1)
        if let action = sandAction(
            source: source, destination: firstDiagonal, direction: direction, maximumY: maximumY,
            canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
        ) { return action }
        let secondDiagonal = CellPosition(x: source.x - direction, y: source.y - 1)
        if let action = sandAction(
            source: source, destination: secondDiagonal, direction: direction, maximumY: maximumY,
            canVisit: canVisit, materialAt: materialAt, moved: moved, rng: rng
        ) { return action }
        return MaterialAction()
    }

    private static func sandAction(
        source: CellPosition,
        destination: CellPosition,
        direction: Int,
        maximumY: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        moved: MovedTracker,
        rng: () -> Bool
    ) -> MaterialAction? {
        guard canVisit(destination) else { return nil }
        let target = materialAt(destination)
        var displaced: CellPosition?
        if target == .water || target == .oil {
            guard !moved.contains(destination) else { return nil }
            displaced = MaterialMovement.displacedLiquidDestination(
                source: source, destination: destination, direction: direction,
                maximumY: maximumY, canVisit: canVisit, material: materialAt, rng: rng
            )
        } else if target != .empty {
            return nil
        }
        guard target == .empty || displaced != nil else { return nil }

        var action = MaterialAction(
            writes: [(source, .empty), (destination, .sand)],
            moved: [destination],
            thermalTransfers: [(source, destination)]
        )
        if let displaced {
            action.writes.append((displaced, target))
            action.moved.append(displaced)
            action.thermalTransfers.append((destination, displaced))
        }
        return action
    }

    private static func steamFallback(
        source: CellPosition,
        state: ThermalCellState,
        destinations: [CellPosition],
        direction: Int,
        maximumY: Int,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        moved: MovedTracker,
        thermal: (CellPosition) -> ThermalCellState,
        rng: () -> Bool,
        motionAfterBlock: MaterialMotionState
    ) -> MaterialAction {
        for destination in destinations {
            guard canVisit(destination), !moved.contains(destination) else { continue }
            let targetMaterial = materialAt(destination)
            let dy = destination.y - source.y
            guard dy >= 0 else { continue }
            if targetMaterial == .empty {
                return MaterialAction(
                    writes: [(source, .empty), (destination, .steam)],
                    moved: [destination],
                    thermalTransfers: [(source, destination)],
                    thermalWrites: [(destination, state), (source, .zero)],
                    motionWrites: [(source, .zero), (destination, motionAfterBlock)]
                )
            }
            guard dy > 0, targetMaterial == .water || targetMaterial == .oil else { continue }
            let sideOrder = rng() ? [-1, 1] : [1, -1]
            var displaced: CellPosition?
            for dx in sideOrder {
                let side = CellPosition(x: destination.x + dx, y: destination.y)
                if canVisit(side) && materialAt(side) == .empty {
                    displaced = side
                    break
                }
            }
            if displaced == nil, destination.y < maximumY {
                for y in (destination.y + 1)...maximumY {
                    let above = CellPosition(x: destination.x, y: y)
                    guard canVisit(above) else { break }
                    let aboveMaterial = materialAt(above)
                    if aboveMaterial == .empty {
                        displaced = above
                        break
                    }
                    guard aboveMaterial == .water || aboveMaterial == .oil else { break }
                }
            }
            if let displaced {
                return MaterialAction(
                    writes: [(source, .empty), (destination, .steam), (displaced, targetMaterial)],
                    moved: [destination, displaced],
                    thermalTransfers: [(source, destination), (destination, displaced)],
                    thermalWrites: [(destination, state), (source, .zero)],
                    motionWrites: [(source, .zero), (destination, motionAfterBlock)]
                )
            }
            return MaterialAction(
                writes: [(source, targetMaterial), (destination, .steam)],
                moved: [destination],
                thermalTransfers: [(source, destination)],
                thermalWrites: [(destination, state), (source, thermal(source))],
                motionWrites: [(source, .zero), (destination, motionAfterBlock)]
            )
        }
        return MaterialAction(
            thermalWrites: [(source, state)],
            motionWrites: [(source, motionAfterBlock)]
        )
    }
}
