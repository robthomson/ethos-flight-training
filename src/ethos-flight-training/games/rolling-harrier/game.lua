local buildTrainer = assert(loadfile("SCRIPTS:/ethos-flight-training/games/shared/trainer-core.lua"))()

return buildTrainer({
    id = "rolling-harrier",
    title = "Rolling Harrier Trainer",
    modeLabel = "Rolling Harrier",
    configFile = "rolling-harrier.cfg",
    thresholds = {
        rudder = 300,
        elevator = 180,
        centerDeadband = 120,
        overshoot = nil,
        stepTimeout = nil,
        rollIntent = 300
    }
})
