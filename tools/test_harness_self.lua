-- Map click, quest text and slash checks that used to run while the shared harness loaded.
-- Usage: lua5.1 tools/test_harness_self.lua <repo>   (repo holds Questmeister/)

dofile((arg[1] or ".") .. "/tools/qm_harness.lua")
harnessSelfTest()
io.write(string.format("RESULT passed=%d failed=%d\n", passed, failed))
if failed > 0 then os.exit(1) end
io.write("OK harness-self\n")
