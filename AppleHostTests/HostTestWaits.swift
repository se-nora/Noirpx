import Foundation

/// Upper bound for every hang-guard wait in AppleHostTests (fulfillments,
/// loading and poll loops, semaphores). Generous because delivery gates run
/// hosted tests at background priority, 20-100x slower; a guard returns as
/// soon as its condition holds, so the limit only bounds a real hang. Timing
/// assertions ("nothing within N ms") keep their own short, commented waits.
let hostTestHangLimit: TimeInterval = 600
