local gameRoot = os.getenv("TF3_GAME_DIR")
if not gameRoot or gameRoot == "" then
    gameRoot = assert(os.getenv("HOME"), "Set TF3_GAME_DIR or HOME")
        .. "/.local/share/Steam/steamapps/common/Transport Fever 3"
end

return {
    source_dir = ".",
    include = { "src/**/*.tl", "content/**/*.tl" },
    include_dir = {
        gameRoot .. "/api/tealdef",
        gameRoot .. "/base/tealdef",
    },
    gen_target = "5.3",
    gen_compat = "off",
    global_env_def = "all_def",
}
