-- Offline QA report for farming calibration. This tool is not packed with the addon.
-- Bootstrap is diagnostic only and uses a fixed seed; the addon gate is deterministic.
-- Usage: lua5.1 tools/farm_robustness.lua <repo> <SavedVariables.lua> [more SavedVariables.lua ...]
local root=arg[1] or "."
if not arg[2] then
 io.stderr:write("Usage: lua5.1 tools/farm_robustness.lua <repo> <SavedVariables.lua> [more SavedVariables.lua ...]\n")
 os.exit(2)
end
local QM=dofile(root.."/tools/layers_load.lua")(root)
local R,L,E=QM.Data.Rates,QM.Logic.Learn,QM.Logic.Estimate
local seen,events={},{}
for i=2,#arg do
 local env={}
 local chunk=assert(loadfile(arg[i]))
 setfenv(chunk,env)
 chunk()
 local db=assert(env.QUESTMEISTER_DB,"no QUESTMEISTER_DB in "..arg[i])
 for _,e in ipairs(db.playLog and db.playLog.events or {}) do
   local key=table.concat({tostring(e.t),tostring(e.type),tostring(e.char),tostring(e.mobId),tostring(e.questId)},"|")
   if not seen[key] then seen[key]=true; e.ord=#events+1; events[#events+1]=e end
 end
end
table.sort(events,function(a,b)
 if a.t==b.t then return a.ord<b.ord end
 return a.t<b.t
end)
local st=R.FromEvents(events)
local characters={}
for key in pairs(st.cells) do
 if type(key)=="string" and key:sub(1,#R.FARM_PREFIX)==R.FARM_PREFIX then
   characters[#characters+1]=key:sub(#R.FARM_PREFIX+1)
 end
end
table.sort(characters)

local function pct(x) return x and string.format("%+.2f%%",x*100) or "n/a" end

local orig=L.Kill
local scale=1
L.Kill=function(...)
 local k=orig(...)
 if scale~=1 and k then
   local c={} for a,b in pairs(k) do c[a]=b end
   c.value=k.value*scale
   return c
 end
 return k
end

for _,c in ipairs(characters) do
 local cells=L.Cells(R.List(st.cells))
 local cell=cells["farmactive:"..c]
 local cal=L.FarmCalibration(cells,c,E.MobXp)
 print(string.format("== %s sessions=%d pass=%s logged=%s model=%s error=%s fraction=%.4f",c,cell.sessions,tostring(cal.pass),
   cal.logged and string.format("%.2f",cal.logged) or "-",cal.model and string.format("%.2f",cal.model) or "-",pct(cal.error),cal.fraction))
 local entries=cell.cal and cell.cal.entries or {}
 local loo={}
 for i in ipairs(cal.leaveOneOut or {}) do loo[#loo+1]=pct(cal.leaveOneOut[i]) end
 print("gate leave-one-out: "..table.concat(loo,", "))
 for i=1, #entries do
   local one=L.FarmSessionCheck(cells,{entries[i]},E.MobXp,c)
   local e=entries[i]
   local rest={}
   for j,x in ipairs(entries) do if j~=i then rest[#rest+1]=x end end
   local leave=L.FarmSessionCheck(cells,rest,E.MobXp,c)
   local sum,w=0,0
   for _,m in pairs(e.mobs) do
     local k=L.Kill(cells,m.mob-m.level,m.elite==true)
     sum=sum+E.MobXp(m.mob,m.level,m.elite==true)/k.value*60*cal.fraction*m.weighted
     w=w+m.weighted
   end
   local logged=e.xp/e.span*60
   print(string.format(" S%d span=%.0f chain=%.0f logged=%.2f applied=%.2f error at applied fraction=%s own shrunk error=%s leave-out=%s",
     i,e.span,e.chain,logged,w>0 and sum/w or 0,w>0 and logged>0 and pct((sum/w)/logged-1) or "n/a",pct(one and one.error),pct(leave and leave.error)))
 end
 local all=L.FarmSessionCheck(cells,entries,E.MobXp,c)
 print("full: "..pct(all and all.error))
 for _,f in ipairs({0.95,1.05}) do
   scale=f
   local fresh=L.Cells(R.List(st.cells))
   local r=L.FarmSessionCheck(fresh,entries,E.MobXp,c)
   local g=L.FarmCalibration(fresh,c,E.MobXp)
   local t={} for _,x in ipairs(g.leaveOneOut or {}) do t[#t+1]=pct(x) end
   print(string.format("killTime x%.2f: %s gate=%s leave-one-out %s",f,pct(r and r.error),tostring(g.pass),table.concat(t,", ")))
   scale=1
 end
 local saved=L.KILL_K
 for _,kk in ipairs({6,12,24}) do
   L.KILL_K=kk
   local fresh=L.Cells(R.List(st.cells))
   local r=L.FarmSessionCheck(fresh,entries,E.MobXp,c)
   local g=L.FarmCalibration(fresh,c,E.MobXp)
   local t={} for _,x in ipairs(g.leaveOneOut or {}) do t[#t+1]=pct(x) end
   print(string.format("KILL_K=%d: %s gate=%s leave-one-out %s",kk,pct(r and r.error),tostring(g.pass),table.concat(t,", ")))
 end
 L.KILL_K=saved

 if #entries>=2 then
   local seed=12345
   local function rand(n)
     seed=(seed*48271)%2147483647
     return seed%n+1
   end
   local vals,sum,pass={},0,0
   for b=1,2000 do
     local sample={}
     for j=1,#entries do sample[j]=entries[rand(#entries)] end
     local r=L.FarmSessionCheck(cells,sample,E.MobXp,c)
     if r then
       vals[#vals+1]=r.error
       sum=sum+r.error
       if math.abs(r.error)<=0.10 then pass=pass+1 end
     end
   end
   table.sort(vals)
   local n=#vals
   local mean=sum/n
   local var=0
   for _,v in ipairs(vals) do var=var+(v-mean)^2 end
   local lo=vals[math.floor(0.05*(n-1))+1]
   local hi=vals[math.ceil(0.95*(n-1))+1]
   print(string.format("bootstrap seed=12345 B=2000 valid=%d mean=%s sd=%.2f%% CI90=[%s, %s] passing=%.1f%%",n,pct(mean),math.sqrt(var/(n-1))*100,pct(lo),pct(hi),pass/2000*100))
 end
end
L.Kill=orig
