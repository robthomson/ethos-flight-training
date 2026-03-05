local buildTrainer = assert(loadfile("SCRIPTS:/ethos-flight-training/games/shared/trainer-core.lua"))()

return buildTrainer({
    id = "rifle-roll",
    title = "Rifle Roll Trainer",
    modeLabel = "Rifle Roll",
    configFile = "rifle-roll.cfg",
    thresholds = {
        rudder = 100,
        elevator = 80,
        centerDeadband = 80,
        overshoot = 250,
        stepTimeout = 2.2,
        rollIntent = 180
    }
})
