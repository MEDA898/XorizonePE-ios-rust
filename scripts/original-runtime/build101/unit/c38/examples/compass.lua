local speed = hv.module("Pace")
local clock = hv.module("Pulse")
local size = hv.slider(speed, "Font", 10, 22, 14)
local speedHud = hv.hud(speed, "Movement", 0.06, 0.25)
local circle = hv.hud(clock, "Rhythm", 0.7, 0.25)
local animate = hv.switch(clock, "Pulse", true)
local reset = hv.button(clock, "Reset", 0.8, 0.4)
local offset = 0
hv.on(speed,"draw",function(e)
  hv.panel(speedHud, 0, 0, 144, 30, 0x221A31CF)
  hv.text(speedHud, 10, 6, string.format("%.2f BPS", e.bps), hv.get(size), 0xFFFFFFFF)
end)
hv.on(clock,"press",function(e)
  if e.id == reset then offset = e.time end
end)
hv.on(clock,"draw",function(e)
  local radius = 8
  if hv.get(animate) then radius = radius + 2 * math.sin((e.time-offset)*3) end
  hv.ring(circle, 14, 14, radius, 0xB393FFFF)
end)
