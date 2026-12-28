-- SERAPH  |  Edit while VEIN is closed. Restart to apply changes.
return {
    -- Unreal key names. The action keys are polled only during gameplay.
    flyKey = "G", shieldKey = "H", smiteKey = "Q", statusKey = "F6", pairKey = "F7",
    -- A host must first invite one guest with F7, then the guest accepts.
    -- When enabled, accepting and guest ability hotkeys use local chat.
    -- Turn off to type "Seraph join", "Seraph wings" etc. yourself.
    chatShortcuts = true,
    upKey = "SpaceBar", downKey = "LeftControl",
    forwardKey = "W", backKey = "S", leftKey = "A", rightKey = "D",

    -- The first two values control distance in metres. Agility 0 = 75 m.
    baseRange = 75, metresPerLevel = 10,
    speed = 15, verticalSpeed = 8, rechargeSeconds = 16,
    -- Guard and pulse cooldowns run from activation.
    shieldDuration = 6, shieldCooldown = 25,
    smiteRadius = 8, smiteDamage = 150, smiteCooldown = 8,
    showNotifications = true,
    -- Model alignment in centimetres / degrees relative to the held weapon.
    -- "auto" uses the long axis of the original weapon. Or choose X, Y or Z.
    weaponAxis = "auto", weaponFlip = false, weaponTwist = 0,
    weaponOffset = { X=0, Y=0, Z=0 }, wingBack = 22, wingHeight = 42,
    -- The host checks both characters before starting the timer. The guest
    -- waits for the local character and the two replicated player states.
    startupSeconds = 15, autoKit = true,
    -- Resume only an already accepted pair on this connection, after a
    -- replacement character has passed the same startup delay.
    resumePair = true,
    -- Keep model arrays, animation and item labeling out of the default path.
    -- Set simpleWings to false for the experimental procedural models.
    visuals = true, simpleWings = true, animateWings = false, labelItems = false,
    -- Leave these on for the first run. Disable hooks only for solo diagnosis.
    enableHooks = true, traceNative = true
}
