-- A layer of the raid's over HeartGold's field (the Gen 3 engine's ui stack): a state on the DS game's
-- own screen stack, which holds the field still while it is up. It is black there; the raid itself is
-- drawn over the whole window by main's render.hud.
return function(mod, H)
  local Stack = {}
  H.stand["src.ui.game3.stack"] = Stack
  local up = {}   -- id -> state

  function Stack.push(id, layer)
    local g = H.game()
    if not (g and g.stack) then error("no game to put a layer on", 0) end
    if up[id] then return end
    local state = { isOpaque = true, dsCanvas = true, maxRaids = id }
    function state.update(_, dt)
      if layer.handleInput then layer.handleInput(g.input) end
      -- (a press may have closed it)
      if up[id] == state and layer.update then layer.update(dt) end
    end
    function state.draw() end
    up[id] = state
    g.stack:push(state)
  end
  function Stack.pop(id)
    local g, state = H.game(), up[id]
    up[id] = nil
    if not (g and g.stack and state) then return end
    if g.stack:top() == state then g.stack:pop(); return end
    for i = #g.stack.states, 1, -1 do
      if g.stack.states[i] == state then table.remove(g.stack.states, i) end
    end
  end
  function Stack.has(id) return up[id] ~= nil end
  function Stack.busy()
    local g = H.game()
    return g ~= nil and g.stack ~= nil and g.stack:top() ~= nil
  end
end
