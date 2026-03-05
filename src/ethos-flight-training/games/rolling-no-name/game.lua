local buildTrainer = assert(loadfile("SCRIPTS:/ethos-flight-training/games/shared/trainer-core.lua"))()

return buildTrainer({
    id = "rolling-no-name",
    title = "Rolling No Name Trainer",
    modeLabel = "Rolling No Name",
    configFile = "rolling-no-name.cfg",
    centerBetweenSteps = false,
    requireRollDirection = true,
    thresholds = {
        rudder = 240,
        elevator = 180,
        centerDeadband = 110,
        overshoot = nil,
        stepTimeout = nil,
        stepHold = nil,
        rollIntent = 280
    },
    -- Pulsing pattern while holding rudder+aileron on one side:
    -- Left hold:  Down, Up, Down, Up
    -- Right hold: Up, Down, Up, Down
    sequence = {
        {
            name = "Pulse 1",
            channel = "ele",
            dir = {right = -1, left = 1},
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = 1, left = -1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = "Pulse 2",
            channel = "ele",
            dir = {right = 1, left = -1},
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = 1, left = -1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = "Pulse 3",
            channel = "ele",
            dir = {right = -1, left = 1},
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = 1, left = -1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = "Pulse 4",
            channel = "ele",
            dir = {right = 1, left = -1},
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = 1, left = -1},
                    threshold = "rollIntent"
                }
            }
        }
    }
})
