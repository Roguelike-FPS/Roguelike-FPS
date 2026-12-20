return function(ctx, t)
	local PlaceConfig = require((ctx.Server :: any).Common.PlaceConfig)
	t.test("게임 ID로 장소 ID를 고른다", function()
		local tbl = { [111] = { lobby = 1, match = 2 } }
		t.eq((PlaceConfig.resolve(tbl, 111) :: any).match, 2)
		t.eq(PlaceConfig.resolve(tbl, 0), nil)
	end)
end
