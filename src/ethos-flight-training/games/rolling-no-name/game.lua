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
    -- Four-corner transmitter pattern.
    -- "Down elevator" here means stick top / push.
    -- Aileron is held for the chosen roll direction while rudder/elevator cycle.
    -- Right roll: left rudder + down elevator -> left rudder + up elevator
    --             -> right rudder + up elevator -> right rudder + down elevator
    -- Left roll mirrors the rudder side.
    sequence = {
        {
            name = {right = "Down Elevator + Left Rudder", left = "Down Elevator + Right Rudder"},
            channel = "ele",
            dir = 1,
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = -1, left = 1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = -1, left = 1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = {right = "Up Elevator + Left Rudder", left = "Up Elevator + Right Rudder"},
            channel = "ele",
            dir = -1,
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = -1, left = 1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = -1, left = 1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = {right = "Up Elevator + Right Rudder", left = "Up Elevator + Left Rudder"},
            channel = "ele",
            dir = -1,
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = -1, left = 1},
                    threshold = "rollIntent"
                }
            }
        },
        {
            name = {right = "Down Elevator + Right Rudder", left = "Down Elevator + Left Rudder"},
            channel = "ele",
            dir = 1,
            threshold = "elevator",
            requires = {
                {
                    channel = "rud",
                    dir = {right = 1, left = -1},
                    threshold = "rudder"
                },
                {
                    channel = "ail",
                    dir = {right = -1, left = 1},
                    threshold = "rollIntent"
                }
            }
        }
    }
})
