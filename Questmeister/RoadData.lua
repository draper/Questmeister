-- Questmeister RoadData.lua (0.2.1 work, Dec 5 2026): seed road graph for Questmeister's own
-- navigation (Guide.lua). Our own data. Nothing here comes from Shortest Path Forever.
--
-- Where the points come from (see SPEC "Own navigation"):
--   * The capital (uiMap 1453): spawn points of the city's guards, patrollers and royal guards
--     (Questie's public NPC data, NPC 68, 1756, 1976), which stand on streets, bridges and
--     gates, joined by hand into streets. A few points between them are interpolated.
--   * Elwynn, Westfall, Redridge, Duskwood: town anchors from Questie NPC spawns (Marshal
--     Dughan, Guard Thomas, the city guards posted on the roads, Gryan Stoutmantle, Thor,
--     Ariena Stormfeather, Felicia Maline and others), plus hand-placed road bends from
--     public map coordinates. Redridge and Duskwood are rough and need a recording pass.
--   * Better data comes from walking: /questmeister navrec on records where you start and
--     stop moving and /questmeister navmark marks a spot; tools/navgraph.py turns the saved
--     points into nodes and edges for this file.
-- Format: nodes[key] = { uiMapID, x, y (0-100), label }; edges are "a b" pairs, walkable both
-- ways. Nodes on different maps can be joined: distances use world yards.
local _, QM = ...

QM.NAV_ROADS = {
    version = 1,
    nodes = {
        -- The capital, uiMap 1453 (retail-style layout on Forever)
        sw_gate = { 1453, 74.2, 92.8, "City gate" },
        sw_voh = { 1453, 69.5, 82.2, "Valley of Heroes" },
        sw_td_s = { 1453, 66.3, 77.3, "Trade District bridge" },
        sw_td_w = { 1453, 62.4, 77.1, "Trade District west bridge" },
        sw_td = { 1453, 66.0, 72.5, "Trade District" },
        sw_fm = { 1453, 71.0, 72.4, "Gryphon master" },
        sw_td_c = { 1453, 64.0, 71.6, "Trade District" },
        sw_td_n = { 1453, 66.2, 64.1, "Trade District north" },
        sw_td_nb = { 1453, 64.2, 59.2, "Cathedral bridge" },
        sw_cath_s = { 1453, 58.6, 53.5, "Cathedral Square" },
        sw_cath_w = { 1453, 52.8, 55.8, "Cathedral Square west" },
        sw_cath_w2 = { 1453, 49.5, 52.7, "Cathedral Square west" },
        sw_cath_nw = { 1453, 55.9, 49.0, "Cathedral Square north" },
        sw_cath_n = { 1453, 59.3, 46.1, "Cathedral north bridge" },
        sw_keep_a = { 1453, 66.5, 46.3, "Road to the Keep" },
        sw_keep_g = { 1453, 73.5, 46.2, "Keep approach" },
        sw_keep_e = { 1453, 77.0, 46.2, "Keep approach" },
        sw_keep_1 = { 1453, 78.4, 40.8, "Keep stairs" },
        sw_keep_2 = { 1453, 80.0, 37.3, "Keep hall" },
        sw_keep_w = { 1453, 73.3, 34.2, "Keep west wing" },
        sw_lib = { 1453, 75.5, 31.4, "Royal Library" },
        sw_old = { 1453, 77.0, 52.7, "Old Town" },
        sw_mq_e = { 1453, 57.5, 72.6, "Mage Quarter road" },
        sw_mq_b = { 1453, 52.8, 70.8, "Mage Quarter bridge" },
        sw_mq_b2 = { 1453, 49.5, 69.6, "Mage Quarter bridge" },
        sw_mq = { 1453, 45.3, 74.1, "Mage Quarter" },
        sw_lamb = { 1453, 40.5, 84.5, "Slaughtered Lamb" },
        -- Elwynn Forest (1429)
        el_swgate = { 1429, 32.3, 49.8, "City bridge" },
        el_r1 = { 1429, 35.3, 53.8, "Road to the city" },
        el_r2 = { 1429, 39.0, 59.5, "Road to the city" },
        el_gold = { 1429, 42.0, 65.0, "Goldshire" },
        el_inn = { 1429, 43.6, 65.6, "Lion's Pride Inn" },
        el_n1 = { 1429, 44.6, 57.5, "Northshire road" },
        el_ns_gate = { 1429, 45.6, 49.2, "Northshire road" },
        el_ns = { 1429, 48.3, 42.5, "Northshire Abbey" },
        el_w1 = { 1429, 38.0, 68.5, "Westbrook road" },
        el_w2 = { 1429, 32.0, 71.0, "Westbrook road" },
        el_wb = { 1429, 25.3, 72.4, "Westbrook Garrison" },
        el_w3 = { 1429, 24.8, 76.5, "Westfall road" },
        el_wbr = { 1429, 24.2, 80.3, "Westfall bridge" },
        el_wex = { 1429, 20.8, 79.6, "Road to Westfall" },
        el_e1 = { 1429, 48.5, 64.5, "East road" },
        el_e2 = { 1429, 56.6, 71.0, "East road" },
        el_e3 = { 1429, 64.0, 70.5, "East road" },
        el_thomas = { 1429, 74.0, 72.4, "Guard Thomas's bridge" },
        el_e4 = { 1429, 79.0, 74.5, "East road" },
        el_e5 = { 1429, 84.2, 79.2, "East guard post" },
        el_e6 = { 1429, 90.0, 79.5, "Road to Redridge" },
        -- Westfall (1436)
        wf_e3 = { 1436, 67.5, 68.5, "Road from Elwynn" },
        wf_e2 = { 1436, 64.5, 60.5, "East road" },
        wf_e1 = { 1436, 60.5, 53.5, "East road" },
        wf_sh = { 1436, 56.4, 50.5, "Sentinel Hill" },
        wf_n1 = { 1436, 55.0, 38.0, "North road" },
        wf_furl = { 1436, 51.5, 24.0, "Furlbrow's farm road" },
        wf_s1 = { 1436, 51.5, 60.0, "South road" },
        wf_moon = { 1436, 44.0, 66.0, "Moonbrook" },
        -- Redridge Mountains (1433), rough
        rr_tc = { 1433, 15.5, 71.0, "Three Corners" },
        rr_r1 = { 1433, 20.0, 65.5, "Lakeshire road" },
        rr_fm = { 1433, 25.8, 59.0, "Lakeshire gryphon master" },
        rr_r2 = { 1433, 24.5, 53.5, "Lakeshire road" },
        rr_town = { 1433, 25.0, 46.0, "Lakeshire" },
        -- Duskwood (1431), rough
        dw_n1 = { 1431, 79.5, 32.0, "Road from Three Corners" },
        dw_fm = { 1431, 77.4, 44.5, "Darkshire gryphon master" },
        dw_dark = { 1431, 75.0, 46.0, "Darkshire" },
        dw_w1 = { 1431, 62.0, 50.0, "West road" },
        dw_dodds = { 1431, 45.1, 67.0, "West road" },
    },
    edges = {
        "sw_gate sw_voh", "sw_voh sw_td_s", "sw_td_s sw_td", "sw_td sw_fm", "sw_td sw_td_c",
        "sw_td_s sw_td_w", "sw_td_w sw_mq_e", "sw_td_c sw_td_n", "sw_td sw_td_n", "sw_td_n sw_td_nb",
        "sw_td_nb sw_cath_s", "sw_cath_s sw_cath_w", "sw_cath_s sw_cath_nw", "sw_cath_nw sw_cath_n",
        "sw_cath_w sw_cath_w2", "sw_cath_w2 sw_cath_nw", "sw_cath_n sw_keep_a", "sw_keep_a sw_keep_g",
        "sw_keep_g sw_keep_e", "sw_keep_e sw_keep_1", "sw_keep_1 sw_keep_2", "sw_keep_2 sw_keep_w",
        "sw_keep_w sw_lib", "sw_keep_e sw_old", "sw_mq_e sw_mq_b", "sw_mq_b sw_mq_b2", "sw_mq_b2 sw_mq",
        "sw_mq sw_lamb",
        "sw_gate el_swgate",
        "el_swgate el_r1", "el_r1 el_r2", "el_r2 el_gold", "el_gold el_inn", "el_gold el_n1",
        "el_n1 el_ns_gate", "el_ns_gate el_ns", "el_gold el_w1", "el_w1 el_w2", "el_w2 el_wb",
        "el_wb el_w3", "el_w3 el_wbr", "el_wbr el_wex", "el_inn el_e1", "el_e1 el_e2", "el_e2 el_e3",
        "el_e3 el_thomas", "el_thomas el_e4", "el_e4 el_e5", "el_e5 el_e6",
        "el_wex wf_e3", "wf_e3 wf_e2", "wf_e2 wf_e1", "wf_e1 wf_sh", "wf_sh wf_n1", "wf_n1 wf_furl",
        "wf_sh wf_s1", "wf_s1 wf_moon",
        "el_e6 rr_tc", "rr_tc rr_r1", "rr_r1 rr_fm", "rr_fm rr_r2", "rr_r2 rr_town",
        "rr_tc dw_n1", "dw_n1 dw_fm", "dw_fm dw_dark", "dw_dark dw_w1", "dw_w1 dw_dodds",
    },
}
