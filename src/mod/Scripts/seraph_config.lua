-- SERAPH  |  Edit while VEIN is closed. Restart to apply changes.
return {
    -- Unreal key names. The action keys are polled only during gameplay.
    flyKey = "G", shieldKey = "H", smiteKey = "Q", statusKey = "F6", pairKey = "F7",
    -- A host must first invite one guest with F7, then the guest accepts.
    -- When enabled, accepting and guest ability hotkeys use local chat.
    -- Turn off to type "Seraph join", "Seraph wings" etc. yourself.
    chatShortcuts = true, chargeKey = "F8",
    -- Leave the native Taser unloaded for left-click phaser use.
    phaserMouse = true,
    -- Shift + the charge key, on the host only, checks one dead zombie.
    corpseKeyEnabled = true,
    upKey = "SpaceBar", downKey = "LeftControl",
    forwardKey = "W", backKey = "S", leftKey = "A", rightKey = "D",

    -- Agility 0 starts at 112.5 m. Each level still adds 10 m.
    baseRange = 112.5, metresPerLevel = 10,
    speed = 15, verticalSpeed = 8, rechargeSeconds = 8,
    -- Guard and pulse cooldowns run from activation.
    shieldDuration = 9, shieldCooldown = 12.5,
    smiteRadius = 8, smiteDamage = 150, smiteCooldown = 8,
    -- Q uses the equipped relic. F8 recharges a held phaser at a switch.
    phaserShots = 12, phaserDamage = 180, phaserRange = 35,
    phaserCooldown = 0.75, switchRange = 2.5,
    bladeDamage = 220, bladeRange = 3, bladeCooldown = 2,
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
