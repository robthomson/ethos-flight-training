local function buildTrainer(def)
    local game = {}

    local AILERON_SOURCE_MEMBER = 3
    local ELEVATOR_SOURCE_MEMBER = 1
    local RUDDER_SOURCE_MEMBER = 0

    local CH_ELE = "ele"
    local CH_RUD = "rud"
    local CH_AIL = "ail"

    local ACTIVE_RENDER_FPS = 35
    local IDLE_RENDER_FPS = 12
    local ACTIVE_INVALIDATE_DT = 1 / ACTIVE_RENDER_FPS
    local IDLE_INVALIDATE_DT = 1 / IDLE_RENDER_FPS

    local ERROR_FRAMES_REQUIRED = 3

    local CONFIG_VERSION = 3
    local CONFIG_BUTTON_CATEGORY = 0
    local CONFIG_BUTTON_VALUE = 128

    local GAME_ID = def.id or "trainer"
    local TITLE = def.title or "Trainer"
    local MODE_LABEL = def.modeLabel or TITLE
    local CONFIG_FILE = def.configFile or (GAME_ID .. ".cfg")
    local REQUIRE_CENTER_BETWEEN_STEPS = def.centerBetweenSteps ~= false
    local REQUIRE_ROLL_DIRECTION = def.requireRollDirection ~= false
    local INVERT_ROLL_DIRECTION = def.invertRollDirection == true

    local DEFAULT_THRESHOLDS = {
        rudder = def.thresholds and def.thresholds.rudder or 300,
        elevator = def.thresholds and def.thresholds.elevator or 180,
        centerDeadband = def.thresholds and def.thresholds.centerDeadband or 120,
        overshoot = def.thresholds and def.thresholds.overshoot or nil,
        stepTimeout = def.thresholds and def.thresholds.stepTimeout or nil,
        stepHold = def.thresholds and def.thresholds.stepHold or nil,
        rollIntent = def.thresholds and def.thresholds.rollIntent or 280
    }

    local DEFAULT_SEQUENCE = {
        {
            name = {right = "Left Rudder", left = "Right Rudder"},
            channel = CH_RUD,
            dir = {right = -1, left = 1},
            threshold = "rudder"
        },
        {
            name = "Push Elevator",
            channel = CH_ELE,
            dir = 1,
            threshold = "elevator"
        },
        {
            name = {right = "Right Rudder", left = "Left Rudder"},
            channel = CH_RUD,
            dir = {right = 1, left = -1},
            threshold = "rudder"
        },
        {
            name = "Pull Elevator",
            channel = CH_ELE,
            dir = -1,
            threshold = "elevator"
        }
    }

    local SEQUENCE_DEFS = def.sequence
    if type(SEQUENCE_DEFS) ~= "table" or #SEQUENCE_DEFS < 1 then
        SEQUENCE_DEFS = DEFAULT_SEQUENCE
    end

    local STEP_COUNT = #SEQUENCE_DEFS

    local function clamp(v, lo, hi)
        if v < lo then
            return lo
        end
        if v > hi then
            return hi
        end
        return v
    end

    local function keyMatches(value, ...)
        for i = 1, select("#", ...) do
            local key = select(i, ...)
            if key and value == key then
                return true
            end
        end
        return false
    end

    local function isKeyCategory(category)
        if type(EVT_KEY) == "number" then
            return category == EVT_KEY
        end
        return category == 0
    end

    local function isConfigButtonEvent(category, value)
        if type(EVT_KEY) == "number" then
            return category == EVT_KEY and value == CONFIG_BUTTON_VALUE
        end
        return category == CONFIG_BUTTON_CATEGORY and value == CONFIG_BUTTON_VALUE
    end

    local function isSettingsOpenEvent(category, value)
        if isConfigButtonEvent(category, value) then
            return true
        end

        if not isKeyCategory(category) then
            return false
        end

        return keyMatches(value, KEY_PAGE_LONG)
    end

    local function isExitKeyEvent(category, value)
        if not isKeyCategory(category) then
            return false
        end
        if keyMatches(value, KEY_EXIT_FIRST, KEY_EXIT_BREAK) then
            return true
        end
        return value == 35
    end

    local function isResetEvent(category, value)
        if not isKeyCategory(category) then
            return false
        end
        return keyMatches(value, KEY_ENTER_FIRST, KEY_ENTER_BREAK, KEY_ENTER_LONG)
    end

    local function nowSeconds()
        if os and os.clock then
            return os.clock()
        end
        return 0
    end

    local function setColor(r, g, b)
        if not (lcd and lcd.color and lcd.RGB) then
            return
        end
        pcall(lcd.color, lcd.RGB(r, g, b))
    end

    local function setFont(font)
        if not (lcd and lcd.font and font) then
            return
        end
        pcall(lcd.font, font)
    end

    local function playTone(freq, duration, pause)
        if not (system and system.playTone) then
            return
        end
        pcall(system.playTone, freq, duration or 30, pause or 0)
    end

    local function resolveAnalogSource(member)
        if not (system and system.getSource) then
            return nil
        end
        local ok, src = pcall(system.getSource, {category = CATEGORY_ANALOG, member = member})
        if ok then
            return src
        end
        return nil
    end

    local function sourceValue(src)
        if not (src and src.value) then
            return 0
        end
        local ok, value = pcall(src.value, src)
        if not ok then
            return 0
        end
        if type(value) == "number" then
            return value
        end
        return tonumber(value) or 0
    end

    local function toSigned16(v)
        if v > 32767 then
            return v - 65536
        end
        if v < -32768 then
            return v + 65536
        end
        return v
    end

    local function normalizeStick(v)
        v = tonumber(v) or 0
        v = toSigned16(v)
        return clamp(v, -1024, 1024)
    end

    local function keepScreenAwake(state)
        if not state then
            return
        end

        local now = nowSeconds()
        if state.lastFocusKick and (now - state.lastFocusKick) < 1.0 then
            return
        end
        state.lastFocusKick = now

        if system and system.resetBacklightTimeout then
            pcall(system.resetBacklightTimeout)
        end

        if system and system.resetFocusTimeout then
            pcall(system.resetFocusTimeout)
            return
        end

        if resetFocusTimeout then
            pcall(resetFocusTimeout)
            return
        end

        if system and system.resetTimeout then
            pcall(system.resetTimeout)
        end
    end

    local function requestTimedInvalidate(state)
        if not (state and lcd and lcd.invalidate) then
            return
        end

        local now = nowSeconds()
        local targetDt = ACTIVE_INVALIDATE_DT
        if state.waitForCenter then
            targetDt = IDLE_INVALIDATE_DT
        end

        if (not state.nextInvalidateAt) or now >= state.nextInvalidateAt then
            state.nextInvalidateAt = now + targetDt
            lcd.invalidate()
        end
    end

    local function forceInvalidate(state)
        if not state then
            return
        end
        state.nextInvalidateAt = 0
        if lcd and lcd.invalidate then
            lcd.invalidate()
        end
    end

    local function safeFormClear()
        if not (form and form.clear) then
            return false
        end

        local ok = pcall(function()
            form.clear()
        end)
        return ok
    end

    local function flushPendingFormClear(state)
        if not state or not state.pendingFormClear then
            return
        end
        if state.settingsFormOpen then
            return
        end
        if safeFormClear() then
            state.pendingFormClear = false
        end
    end

    local function killPendingKeyEvents(keyValue)
        if not (system and system.killEvents) then
            return
        end

        if keyValue ~= nil then
            local ok = pcall(system.killEvents, keyValue)
            if ok then
                return
            end
        end

        pcall(system.killEvents)
    end

    local function suppressExitEvents(state, windowSeconds)
        if not state then
            return
        end
        state.suppressExitUntil = nowSeconds() + (windowSeconds or 0.25)
        killPendingKeyEvents(KEY_EXIT_BREAK)
        killPendingKeyEvents(KEY_EXIT_FIRST)
    end

    local function suppressEnterEvents(state, windowSeconds)
        if not state then
            return
        end
        state.suppressEnterUntil = nowSeconds() + (windowSeconds or 0.20)
        killPendingKeyEvents(KEY_ENTER_BREAK)
        killPendingKeyEvents(KEY_ENTER_FIRST)
    end

    local function configPathCandidates()
        return {
            "SCRIPTS:/ethos-flight-training/games/" .. GAME_ID .. "/" .. CONFIG_FILE
        }
    end

    local function readConfigMap()
        if not (io and io.open) then
            return nil
        end

        local f
        for _, path in ipairs(configPathCandidates()) do
            f = io.open(path, "r")
            if f then
                break
            end
        end

        if not f then
            return nil
        end

        local values = {}
        while true do
            local okRead, line = pcall(f.read, f, "*l")
            if not okRead or not line then
                break
            end
            local parsedKey, parsedValue = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
            if parsedKey and parsedValue then
                values[parsedKey] = parsedValue
            end
        end

        pcall(f.close, f)
        return values
    end

    local function toInt(value, fallback)
        local n = tonumber(value)
        if not n then
            return fallback
        end
        return math.floor(n + 0.5)
    end

    local function toNumber(value, fallback)
        local n = tonumber(value)
        if not n then
            return fallback
        end
        return n
    end

    local function loadThresholds()
        local cfg = readConfigMap() or {}

        local overshootRaw = toInt(cfg.overshoot, DEFAULT_THRESHOLDS.overshoot or 0)
        local stepTimeoutTenthsRaw = toInt(cfg.stepTimeoutTenths, (DEFAULT_THRESHOLDS.stepTimeout and math.floor((DEFAULT_THRESHOLDS.stepTimeout * 10) + 0.5)) or 0)
        local stepHoldTenthsRaw = toInt(cfg.stepHoldTenths, (DEFAULT_THRESHOLDS.stepHold and math.floor((DEFAULT_THRESHOLDS.stepHold * 10) + 0.5)) or 0)

        local thresholds = {
            rudder = clamp(toInt(cfg.rudder, DEFAULT_THRESHOLDS.rudder), 60, 700),
            elevator = clamp(toInt(cfg.elevator, DEFAULT_THRESHOLDS.elevator), 50, 700),
            centerDeadband = clamp(toInt(cfg.centerDeadband, DEFAULT_THRESHOLDS.centerDeadband), 20, 400),
            rollIntent = clamp(toInt(cfg.rollIntent, DEFAULT_THRESHOLDS.rollIntent), 80, 700),
            overshoot = overshootRaw > 0 and clamp(overshootRaw, 120, 900) or nil,
            stepTimeout = stepTimeoutTenthsRaw > 0 and clamp(stepTimeoutTenthsRaw, 5, 200) / 10.0 or nil,
            stepHold = stepHoldTenthsRaw > 0 and clamp(stepHoldTenthsRaw, 1, 50) / 10.0 or nil
        }

        local bestStreak = clamp(toInt(cfg.bestStreak, 0), 0, 99999)

        return thresholds, bestStreak
    end

    local function saveConfig(state)
        if not (state and io and io.open) then
            return false
        end

        local thresholds = state.thresholds or DEFAULT_THRESHOLDS
        local overshoot = thresholds.overshoot and clamp(math.floor((thresholds.overshoot or 0) + 0.5), 120, 900) or 0
        local stepTimeoutTenths = thresholds.stepTimeout and clamp(math.floor((thresholds.stepTimeout * 10) + 0.5), 5, 200) or 0
        local stepHoldTenths = thresholds.stepHold and clamp(math.floor((thresholds.stepHold * 10) + 0.5), 1, 50) or 0

        local payload = {
            "version=" .. tostring(CONFIG_VERSION),
            "bestStreak=" .. tostring(clamp(math.floor(tonumber(state.bestStreak) or 0), 0, 99999)),
            "rudder=" .. tostring(clamp(math.floor(tonumber(thresholds.rudder) or DEFAULT_THRESHOLDS.rudder), 60, 700)),
            "elevator=" .. tostring(clamp(math.floor(tonumber(thresholds.elevator) or DEFAULT_THRESHOLDS.elevator), 50, 700)),
            "centerDeadband=" .. tostring(clamp(math.floor(tonumber(thresholds.centerDeadband) or DEFAULT_THRESHOLDS.centerDeadband), 20, 400)),
            "rollIntent=" .. tostring(clamp(math.floor(tonumber(thresholds.rollIntent) or DEFAULT_THRESHOLDS.rollIntent), 80, 700)),
            "overshoot=" .. tostring(overshoot),
            "stepTimeoutTenths=" .. tostring(stepTimeoutTenths),
            "stepHoldTenths=" .. tostring(stepHoldTenths)
        }

        local f
        for _, path in ipairs(configPathCandidates()) do
            f = io.open(path, "w")
            if f then
                for _, line in ipairs(payload) do
                    f:write(line, "\n")
                end
                pcall(f.close, f)
                return true
            end
        end

        return false
    end

    local function refreshGeometry(state)
        local width = (type(LCD_W) == "number") and LCD_W or 784
        local height = (type(LCD_H) == "number") and LCD_H or 406

        if lcd and lcd.getWindowSize then
            local ok, w, h = pcall(lcd.getWindowSize)
            if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
                width = w
                height = h
            end
        end

        state.windowW = width
        state.windowH = height
    end

    local function resolveSources(state)
        if not state.ailSource then
            state.ailSource = resolveAnalogSource(AILERON_SOURCE_MEMBER)
        end
        if not state.eleSource then
            state.eleSource = resolveAnalogSource(ELEVATOR_SOURCE_MEMBER)
        end
        if not state.rudSource then
            state.rudSource = resolveAnalogSource(RUDDER_SOURCE_MEMBER)
        end
    end

    local function readInputs(state)
        resolveSources(state)
        state.ail = normalizeStick(sourceValue(state.ailSource))
        state.ele = normalizeStick(sourceValue(state.eleSource))
        state.rud = normalizeStick(sourceValue(state.rudSource))
    end

    local function centered(state)
        local t = state.thresholds
        return math.abs(state.ele) < t.centerDeadband and math.abs(state.rud) < t.centerDeadband
    end

    local function rollDirectionFromInput(state)
        local t = state.thresholds
        local ail = state.ail
        if INVERT_ROLL_DIRECTION then
            ail = -ail
        end

        if ail > t.rollIntent then
            return 1
        end
        if ail < -t.rollIntent then
            return -1
        end
        return 0
    end

    local function resolveByDirection(value, isRight)
        if type(value) ~= "table" then
            return value
        end

        local sideKey = isRight and "right" or "left"
        if value[sideKey] ~= nil then
            return value[sideKey]
        end

        if isRight and value[1] ~= nil then
            return value[1]
        end
        if (not isRight) and value[2] ~= nil then
            return value[2]
        end

        return value.default
    end

    local function normalizeChannel(channel)
        if channel == CH_ELE or channel == "elevator" then
            return CH_ELE
        end
        if channel == CH_RUD or channel == "rudder" then
            return CH_RUD
        end
        if channel == CH_AIL or channel == "aileron" then
            return CH_AIL
        end
        return nil
    end

    local function resolveStepThreshold(state, rawThreshold, channel)
        local t = state.thresholds

        if type(rawThreshold) == "string" and type(t[rawThreshold]) == "number" then
            return math.abs(t[rawThreshold])
        end

        local numeric = tonumber(rawThreshold)
        if numeric then
            return math.abs(numeric)
        end

        if channel == CH_ELE then
            return t.elevator
        end
        return t.rudder
    end

    local function resolveStepName(stepDef, isRight, channel, direction)
        local configured = resolveByDirection(stepDef and stepDef.name, isRight)
        if type(configured) == "string" and configured ~= "" then
            return configured
        end

        if channel == CH_ELE then
            return direction > 0 and "Push Elevator" or "Pull Elevator"
        end
        if channel == CH_RUD then
            return direction > 0 and "Right Rudder" or "Left Rudder"
        end

        return "Move"
    end

    local function resolveStepHoldSeconds(state, rawHold)
        if rawHold == nil or rawHold == false then
            return nil
        end

        if rawHold == true then
            local configured = state and state.thresholds and state.thresholds.stepHold
            if configured and configured > 0 then
                return configured
            end
            return nil
        end

        local numeric = tonumber(rawHold)
        if numeric and numeric > 0 then
            return numeric
        end

        return nil
    end

    local function stepFor(state, stepIndex, directionOverride)
        local direction = tonumber(directionOverride) or state.rollDir
        if REQUIRE_ROLL_DIRECTION and direction == 0 then
            return nil
        end

        local stepDef = SEQUENCE_DEFS[stepIndex]
        if type(stepDef) ~= "table" then
            return nil
        end

        local isRight = direction ~= -1
        local channel = normalizeChannel(stepDef.channel)
        if not channel then
            return nil
        end

        local resolvedDir = resolveByDirection(stepDef.dir, isRight)
        local dir = tonumber(resolvedDir)
        if not dir or dir == 0 then
            return nil
        end
        dir = dir > 0 and 1 or -1

        local requires = {}
        if type(stepDef.requires) == "table" then
            for _, requireDef in ipairs(stepDef.requires) do
                if type(requireDef) == "table" then
                    local requireChannel = normalizeChannel(requireDef.channel)
                    local requireDirRaw = resolveByDirection(requireDef.dir, isRight)
                    local requireDir = tonumber(requireDirRaw)
                    if requireChannel and requireDir and requireDir ~= 0 then
                        requires[#requires + 1] = {
                            channel = requireChannel,
                            dir = requireDir > 0 and 1 or -1,
                            threshold = resolveStepThreshold(state, resolveByDirection(requireDef.threshold, isRight), requireChannel)
                        }
                    end
                end
            end
        end

        return {
            name = resolveStepName(stepDef, isRight, channel, dir),
            channel = channel,
            dir = dir,
            threshold = resolveStepThreshold(state, resolveByDirection(stepDef.threshold, isRight), channel),
            holdSeconds = resolveStepHoldSeconds(state, resolveByDirection(stepDef.hold, isRight)),
            requires = requires
        }
    end

    local function channelValue(state, channel)
        if channel == CH_ELE then
            return state.ele
        end
        if channel == CH_RUD then
            return state.rud
        end
        if channel == CH_AIL then
            return state.ail
        end
        return 0
    end

    local function conditionPassed(state, condition)
        local v = channelValue(state, condition.channel)
        return (condition.dir == 1 and v > condition.threshold) or (condition.dir == -1 and v < -condition.threshold)
    end

    local function evalMove(state, step)
        if not step then
            return "wrong"
        end

        if not conditionPassed(state, step) then
            return "wrong"
        end

        if type(step.requires) == "table" then
            for _, requiredCondition in ipairs(step.requires) do
                if not conditionPassed(state, requiredCondition) then
                    return "wrong"
                end
            end
        end

        local v = channelValue(state, step.channel)
        local overshoot = state.thresholds.overshoot
        if overshoot and math.abs(v) > overshoot then
            return "overshoot"
        end

        return "correct"
    end

    local function anyWrongMove(state, step)
        if not step then
            return false
        end

        local allowedChannels = {
            [step.channel] = true
        }
        if type(step.requires) == "table" then
            for _, requiredCondition in ipairs(step.requires) do
                if requiredCondition and requiredCondition.channel then
                    allowedChannels[requiredCondition.channel] = true
                end
            end
        end

        local t = state.thresholds
        if (not allowedChannels[CH_RUD]) and math.abs(state.rud) > t.rudder then
            return true
        end
        if (not allowedChannels[CH_ELE]) and math.abs(state.ele) > t.elevator then
            return true
        end

        return false
    end

    local function resetRunState(state)
        state.stepIndex = 1
        state.waitForCenter = false
        state.stickWasActive = false
        state.errorLatch = false
        state.statusError = false
        state.errorFrames = 0
        state.rollDir = 0
        state.totalRolls = 0
        state.rollStreak = 0
        state.stepStartedAt = nowSeconds()
        state.stepHoldStartedAt = 0
        state.lastErrorReason = ""
        if REQUIRE_ROLL_DIRECTION then
            state.lastMessage = "Set direction with aileron"
        else
            state.lastMessage = "Start sequence"
        end
    end

    local function registerMistake(state, reason)
        if not state.errorLatch then
            playTone(300, 150, 0)
            state.errorLatch = true
        end

        state.statusError = true
        state.lastErrorReason = reason or "Mistake"
        state.rollStreak = 0
    end

    local function registerSuccessStep(state)
        playTone(750, 80, 0)
        state.statusError = false
        state.errorLatch = false
        state.errorFrames = 0
        state.stepHoldStartedAt = 0
        state.waitForCenter = REQUIRE_CENTER_BETWEEN_STEPS
        state.stepIndex = state.stepIndex + 1
        state.stepStartedAt = nowSeconds()

        if state.stepIndex > STEP_COUNT then
            playTone(1200, 220, 0)
            state.stepIndex = 1
            state.rollDir = 0
            state.rollStreak = state.rollStreak + 1
            state.totalRolls = state.totalRolls + 1

            if state.rollStreak > state.bestStreak then
                state.bestStreak = state.rollStreak
                saveConfig(state)
            end

            state.lastMessage = "Complete roll sequence"
        end
    end

    local function updateTrainer(state)
        local now = nowSeconds()

        if REQUIRE_ROLL_DIRECTION then
            local directionNow = rollDirectionFromInput(state)
            if state.rollDir == 0 and state.stepIndex == 1 and not state.waitForCenter then
                if directionNow ~= 0 then
                    state.rollDir = directionNow
                    state.stepStartedAt = now
                    state.lastMessage = directionNow == 1 and "Rolling right sequence" or "Rolling left sequence"
                else
                    state.lastMessage = "Set direction with aileron"
                    return
                end
            end
        end

        local step = stepFor(state, state.stepIndex)

        if state.waitForCenter then
            if centered(state) then
                state.waitForCenter = false
                state.stepStartedAt = now
                state.statusError = false
            else
                state.lastMessage = "Center elevator and rudder"
            end
            state.stepHoldStartedAt = 0
            state.stickWasActive = false
            return
        end

        if not step then
            state.stepHoldStartedAt = 0
            return
        end

        local stepTimeout = state.thresholds.stepTimeout
        if stepTimeout and (now - state.stepStartedAt) > stepTimeout then
            registerMistake(state, "Step timeout")
            state.stepStartedAt = now
            state.stepHoldStartedAt = 0
            state.stickWasActive = false
            return
        end

        local result = evalMove(state, step)
        -- If initial direction guess is wrong, auto-flip on step 1 when opposite pattern matches.
        if REQUIRE_ROLL_DIRECTION and state.stepIndex == 1 and state.rollDir ~= 0 and result ~= "correct" then
            local oppositeDir = -state.rollDir
            local oppositeStep = stepFor(state, state.stepIndex, oppositeDir)
            if oppositeStep then
                local oppositeResult = evalMove(state, oppositeStep)
                if oppositeResult == "correct" then
                    state.rollDir = oppositeDir
                    step = oppositeStep
                    result = oppositeResult
                    state.lastMessage = oppositeDir == 1 and "Rolling right sequence" or "Rolling left sequence"
                end
            end
        end
        local active = result == "correct"

        if active then
            state.statusError = false
            state.errorFrames = 0
            state.errorLatch = false
            state.lastErrorReason = ""

            local holdSeconds = step.holdSeconds
            if holdSeconds and holdSeconds > 0 then
                if not state.stepHoldStartedAt or state.stepHoldStartedAt <= 0 then
                    state.stepHoldStartedAt = now
                end

                local remaining = holdSeconds - (now - state.stepHoldStartedAt)
                if remaining > 0 then
                    state.lastMessage = string.format("Hold %.1fs", remaining)
                else
                    registerSuccessStep(state)
                end
            else
                state.stepHoldStartedAt = 0
            end
        elseif result == "overshoot" then
            state.stepHoldStartedAt = 0
            registerMistake(state, "Overshoot")
        elseif anyWrongMove(state, step) then
            state.stepHoldStartedAt = 0
            state.errorFrames = state.errorFrames + 1
            if state.errorFrames >= ERROR_FRAMES_REQUIRED then
                registerMistake(state, "Wrong axis")
            end
        else
            state.stepHoldStartedAt = 0
            state.errorFrames = 0
            state.errorLatch = false
        end

        if active and (not step.holdSeconds) and not state.stickWasActive then
            registerSuccessStep(state)
        end

        state.stickWasActive = active
    end

    local function closeSettingsForm(state, suppressExit, suppressEnter)
        if not state then
            return
        end

        if suppressExit ~= false then
            suppressExitEvents(state)
        end
        if suppressEnter then
            suppressEnterEvents(state)
        end

        state.settingsFormOpen = false
        state.pendingFormClear = true
        flushPendingFormClear(state)
        forceInvalidate(state)
    end

    local function closestChoiceIndex(currentValue, values)
        local bestIndex = 1
        local bestErr = math.huge
        local target = tonumber(currentValue) or 0
        for i = 1, #values do
            local candidate = tonumber(values[i]) or 0
            local err = math.abs(target - candidate)
            if err < bestErr then
                bestErr = err
                bestIndex = i
            end
        end
        return bestIndex
    end

    local function buildNumberChoices(minValue, maxValue, step, formatter)
        local choices = {}
        local values = {}
        local index = 1
        local value = minValue
        while value <= (maxValue + 0.0001) do
            local rounded = math.floor((value / step) + 0.5) * step
            local label = formatter and formatter(rounded) or tostring(rounded)
            choices[index] = {label, index}
            values[index] = rounded
            index = index + 1
            value = value + step
        end
        return choices, values
    end

    local function addNumericChoiceField(state, label, currentValueFn, applyValueFn, minValue, maxValue, step, formatter)
        local line = form.addLine(label)
        local choices, values = buildNumberChoices(minValue, maxValue, step, formatter)
        form.addChoiceField(
            line,
            nil,
            choices,
            function()
                return closestChoiceIndex(currentValueFn(state), values)
            end,
            function(newIndex)
                local idx = clamp(math.floor(tonumber(newIndex) or 1), 1, #values)
                applyValueFn(state, values[idx])
                saveConfig(state)
                forceInvalidate(state)
            end
        )
    end

    local function openSettingsForm(state)
        if not (form and form.clear and form.addLine and form.addChoiceField) then
            return false
        end

        if not safeFormClear() then
            state.settingsFormOpen = false
            return false
        end

        state.settingsFormOpen = true
        state.pendingFormClear = false

        local infoLine = form.addLine(MODE_LABEL)
        if form.addStaticText then
            form.addStaticText(infoLine, nil, "Settings (Exit/Back to return)")
        end

        addNumericChoiceField(state, "Rudder threshold",
            function(s)
                return s.thresholds.rudder
            end,
            function(s, selected)
                local value = toInt(selected, s.thresholds.rudder)
                s.thresholds.rudder = clamp(toInt(value, s.thresholds.rudder), 60, 700)
            end,
            60, 700, 10,
            function(v)
                return tostring(toInt(v, 0))
            end
        )

        addNumericChoiceField(state, "Elevator threshold",
            function(s)
                return s.thresholds.elevator
            end,
            function(s, selected)
                local value = toInt(selected, s.thresholds.elevator)
                s.thresholds.elevator = clamp(toInt(value, s.thresholds.elevator), 50, 700)
            end,
            50, 700, 10,
            function(v)
                return tostring(toInt(v, 0))
            end
        )

        addNumericChoiceField(state, "Center deadband",
            function(s)
                return s.thresholds.centerDeadband
            end,
            function(s, selected)
                local value = toInt(selected, s.thresholds.centerDeadband)
                s.thresholds.centerDeadband = clamp(toInt(value, s.thresholds.centerDeadband), 20, 400)
            end,
            20, 400, 10,
            function(v)
                return tostring(toInt(v, 0))
            end
        )

        addNumericChoiceField(state, "Roll intent",
            function(s)
                return s.thresholds.rollIntent
            end,
            function(s, selected)
                local value = toInt(selected, s.thresholds.rollIntent)
                s.thresholds.rollIntent = clamp(toInt(value, s.thresholds.rollIntent), 80, 700)
            end,
            80, 700, 10,
            function(v)
                return tostring(toInt(v, 0))
            end
        )

        addNumericChoiceField(state, "Overshoot",
            function(s)
                return s.thresholds.overshoot and clamp(toInt(s.thresholds.overshoot, 0), 120, 900) or 0
            end,
            function(s, selected)
                local value = toInt(selected, 0)
                local parsed = clamp(toInt(value, 0), 0, 900)
                if parsed <= 0 then
                    s.thresholds.overshoot = nil
                else
                    s.thresholds.overshoot = clamp(parsed, 120, 900)
                end
            end,
            0, 900, 20,
            function(v)
                local n = toInt(v, 0)
                if n <= 0 then
                    return "Off"
                end
                return tostring(n)
            end
        )

        addNumericChoiceField(state, "Step timeout",
            function(s)
                return s.thresholds.stepTimeout and clamp(toInt(s.thresholds.stepTimeout * 10, 0), 5, 200) or 0
            end,
            function(s, selected)
                local value = toInt(selected, 0)
                local parsed = clamp(toInt(value, 0), 0, 200)
                if parsed <= 0 then
                    s.thresholds.stepTimeout = nil
                else
                    s.thresholds.stepTimeout = clamp(parsed, 5, 200) / 10.0
                end
            end,
            0, 200, 5,
            function(v)
                local n = toInt(v, 0)
                if n <= 0 then
                    return "Off"
                end
                return string.format("%.1fs", n / 10.0)
            end
        )

        addNumericChoiceField(state, "Step hold",
            function(s)
                return s.thresholds.stepHold and clamp(toInt(s.thresholds.stepHold * 10, 0), 1, 50) or 0
            end,
            function(s, selected)
                local value = toInt(selected, 0)
                local parsed = clamp(toInt(value, 0), 0, 50)
                if parsed <= 0 then
                    s.thresholds.stepHold = nil
                else
                    s.thresholds.stepHold = clamp(parsed, 1, 50) / 10.0
                end
            end,
            0, 50, 1,
            function(v)
                local n = toInt(v, 0)
                if n <= 0 then
                    return "Off"
                end
                return string.format("%.1fs", n / 10.0)
            end
        )

        local bestLine = form.addLine("Best streak")
        if form.addStaticText then
            form.addStaticText(bestLine, nil, tostring(state.bestStreak))
        end

        local function resetBest()
            state.bestStreak = 0
            saveConfig(state)
            playTone(420, 40, 0)
            forceInvalidate(state)
        end

        if form.addButton then
            form.addButton(bestLine, nil, {text = "Reset", press = resetBest})
        elseif form.addTextButton then
            form.addTextButton(bestLine, nil, "Reset", resetBest)
        end

        local backLine = form.addLine("")
        local function backAction()
            closeSettingsForm(state, true, true)
        end

        if form.addButton then
            form.addButton(backLine, nil, {text = "Back to Game", press = backAction})
        elseif form.addTextButton then
            form.addTextButton(backLine, nil, "Back to Game", backAction)
        end

        forceInvalidate(state)
        return true
    end

    local function drawProgress(state, x, y, width)
        local boxSize = clamp(math.floor(width / 10), 22, 44)
        local gap = clamp(math.floor(boxSize * 0.35), 10, 18)
        local totalW = (boxSize * STEP_COUNT) + (gap * (STEP_COUNT - 1))
        local startX = x + math.floor((width - totalW) * 0.5)

        for i = 1, STEP_COUNT do
            local bx = startX + (i - 1) * (boxSize + gap)
            if i < state.stepIndex then
                setColor(46, 194, 96)
                lcd.drawFilledRectangle(bx, y, boxSize, boxSize)
            elseif i == state.stepIndex and not state.waitForCenter then
                setColor(243, 194, 64)
                lcd.drawFilledRectangle(bx, y, boxSize, boxSize)
            else
                setColor(158, 174, 198)
                lcd.drawRectangle(bx, y, boxSize, boxSize, 2)
            end
        end
    end

    local function drawStatusBox(state, x, y, w, h)
        if state.statusError then
            setColor(190, 44, 44)
        else
            setColor(42, 148, 78)
        end
        lcd.drawFilledRectangle(x, y, w, h)

        setColor(240, 245, 252)
        setFont(FONT_STD)
        lcd.drawText(x + 8, y + 8, "Streak " .. tostring(state.rollStreak))
        lcd.drawText(x + 8, y + 26, "Best " .. tostring(state.bestStreak))
        lcd.drawText(x + 8, y + 44, "Rolls " .. tostring(state.totalRolls))
    end

    local function drawHeader(state)
        setColor(16, 23, 34)
        lcd.drawFilledRectangle(0, 0, state.windowW, state.windowH)

        setColor(236, 242, 252)
        setFont(FONT_L_BOLD or FONT_STD)
        lcd.drawText(14, 10, TITLE)

        setColor(172, 184, 206)
        setFont(FONT_XXS or FONT_STD)
        lcd.drawText(16, 34, MODE_LABEL)
    end

    local function drawBody(state)
        local directionText
        if state.rollDir == 1 then
            directionText = "Direction: Rolling Right"
        elseif state.rollDir == -1 then
            directionText = "Direction: Rolling Left"
        else
            directionText = "Direction: Neutral"
        end

        setColor(224, 231, 244)
        setFont(FONT_STD)
        lcd.drawText(16, 62, directionText)

        local step = stepFor(state, state.stepIndex)
        local stepText = "Step " .. tostring(state.stepIndex) .. "/" .. tostring(STEP_COUNT) .. ": "

        if state.waitForCenter then
            stepText = "Center elevator and rudder"
            setColor(243, 194, 64)
        elseif step then
            stepText = stepText .. step.name
            if state.statusError then
                setColor(242, 100, 100)
            else
                setColor(224, 231, 244)
            end
        else
            stepText = "Add aileron to start"
            setColor(172, 184, 206)
        end

        lcd.drawText(16, 84, stepText)

        if state.lastErrorReason ~= "" then
            setColor(246, 118, 118)
            setFont(FONT_XXS or FONT_STD)
            lcd.drawText(16, 106, "Last error: " .. state.lastErrorReason)
        elseif state.lastMessage and state.lastMessage ~= "" then
            setColor(154, 168, 194)
            setFont(FONT_XXS or FONT_STD)
            lcd.drawText(16, 106, state.lastMessage)
        end

        local progY = clamp(math.floor(state.windowH * 0.62), 170, state.windowH - 110)
        drawProgress(state, 16, progY, state.windowW - 180)

        local statusW = 150
        local statusH = 82
        local statusX = state.windowW - statusW - 16
        local statusY = clamp(math.floor(state.windowH * 0.48), 130, state.windowH - statusH - 44)
        drawStatusBox(state, statusX, statusY, statusW, statusH)

        setColor(162, 176, 202)
        setFont(FONT_XXS or FONT_STD)
        lcd.drawText(16, state.windowH - 34, "Enter: reset | Long PAGE: settings | Exit: menu")
    end

    local function createState()
        local loadedThresholds, loadedBestStreak = loadThresholds()

        local state = {
            ailSource = resolveAnalogSource(AILERON_SOURCE_MEMBER),
            eleSource = resolveAnalogSource(ELEVATOR_SOURCE_MEMBER),
            rudSource = resolveAnalogSource(RUDDER_SOURCE_MEMBER),
            ail = 0,
            ele = 0,
            rud = 0,
            stepIndex = 1,
            waitForCenter = false,
            stickWasActive = false,
            errorLatch = false,
            statusError = false,
            errorFrames = 0,
            rollDir = 0,
            rollStreak = 0,
            bestStreak = loadedBestStreak or 0,
            totalRolls = 0,
            stepStartedAt = nowSeconds(),
            stepHoldStartedAt = 0,
            lastFrameAt = 0,
            nextInvalidateAt = 0,
            lastFocusKick = 0,
            lastErrorReason = "",
            lastMessage = "Set direction with aileron",
            windowW = (type(LCD_W) == "number") and LCD_W or 784,
            windowH = (type(LCD_H) == "number") and LCD_H or 406,
            thresholds = loadedThresholds,
            settingsFormOpen = false,
            pendingFormClear = false,
            suppressExitUntil = 0,
            suppressEnterUntil = 0
        }

        refreshGeometry(state)
        return state
    end

    function game.create()
        return createState()
    end

    function game.wakeup(state)
        if not state then
            return
        end

        flushPendingFormClear(state)
        refreshGeometry(state)

        if state.settingsFormOpen then
            return
        end

        keepScreenAwake(state)
        requestTimedInvalidate(state)
    end

    function game.event(state, category, value)
        if not state then
            return false
        end

        local now = nowSeconds()
        if state.suppressExitUntil and now < state.suppressExitUntil then
            if category == EVT_CLOSE then
                return true
            end
            if isExitKeyEvent(category, value) then
                return true
            end
        elseif state.suppressExitUntil and state.suppressExitUntil ~= 0 then
            state.suppressExitUntil = 0
        end

        if state.suppressEnterUntil and now < state.suppressEnterUntil then
            if isResetEvent(category, value) then
                return true
            end
        elseif state.suppressEnterUntil and state.suppressEnterUntil ~= 0 then
            state.suppressEnterUntil = 0
        end

        if state.settingsFormOpen then
            if category == EVT_CLOSE then
                closeSettingsForm(state, true, true)
                return true
            end
            if isExitKeyEvent(category, value) then
                closeSettingsForm(state, true, true)
                return true
            end
            return false
        end

        if category == EVT_CLOSE then
            return false
        end

        if isSettingsOpenEvent(category, value) then
            local okOpen, opened = pcall(openSettingsForm, state)
            if okOpen and opened then
                return true
            end
            return false
        end

        if isExitKeyEvent(category, value) then
            return false
        end

        if isResetEvent(category, value) then
            resetRunState(state)
            playTone(520, 60, 0)
            return true
        end

        return false
    end

    function game.paint(state)
        if not state then
            return
        end

        flushPendingFormClear(state)
        if state.settingsFormOpen then
            return
        end

        local now = nowSeconds()
        if state.lastFrameAt <= 0 then
            state.lastFrameAt = now
        end

        local dt = now - state.lastFrameAt
        state.lastFrameAt = now
        if dt < 0 then
            dt = 0
        elseif dt > 0.2 then
            dt = 0.2
        end

        readInputs(state)
        updateTrainer(state)

        drawHeader(state)
        drawBody(state)
    end

    function game.close(state)
        if type(state) ~= "table" then
            return
        end

        if state.settingsFormOpen then
            closeSettingsForm(state, false, false)
        else
            flushPendingFormClear(state)
        end

        state.waitForCenter = false
        state.stickWasActive = false
        state.errorLatch = false
        state.statusError = false
        state.errorFrames = 0
        state.rollDir = 0
        state.nextInvalidateAt = 0

        if collectgarbage then
            pcall(collectgarbage, "collect")
            pcall(collectgarbage, "collect")
        end
    end

    return game
end

return buildTrainer
