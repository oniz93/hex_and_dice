package game

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/teomiscia/hexbattle/internal/config"
	"github.com/teomiscia/hexbattle/internal/dice"
	"github.com/teomiscia/hexbattle/internal/hex"
	"github.com/teomiscia/hexbattle/internal/model"
	"github.com/teomiscia/hexbattle/internal/ws"
)

func troopIDForOwner(gs *GameState, ownerID string) string {
	for id, t := range gs.Troops {
		if t.OwnerID == ownerID {
			return id
		}
	}
	return ""
}

func structureIDForOwner(gs *GameState, ownerID string) string {
	for id, s := range gs.Structures {
		if s.OwnerID == ownerID {
			return id
		}
	}
	return ""
}

func TestVisionRangeFromBalanceAndModels(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithStructure(model.StructureOutpost, "p1", hex.NewCoord(1, -1, 0)).
		Build()

	troop := gs.PlayerTroops("p1")[0]
	if troop.VisionRange <= 0 {
		t.Fatalf("expected troop vision range > 0, got %d", troop.VisionRange)
	}
	if troop.VisionRange < troop.Mobility {
		t.Fatalf("expected troop vision (%d) >= mobility (%d)", troop.VisionRange, troop.Mobility)
	}
	structs := gs.PlayerStructures("p1")
	if len(structs) != 1 || structs[0].VisionRange <= 0 {
		t.Fatalf("expected structure vision range > 0, got %+v", structs)
	}

	// Legacy config with no vision_range falls back to a sane value.
	LoadBalance(&config.BalanceData{
		Economy: config.EconomyConfig{StartingCoins: 1000, PassiveIncome: 100, StructureIncome: 50},
		Troops: map[string]config.TroopConfig{
			"marine": {Cost: 100, HP: 10, ATK: 3, DEF: 14, Mobility: 3, Range: 1, Damage: "1D6+1"},
		},
		Structures: map[string]config.StructureConfig{
			"outpost": {HP: 8, ATK: 2, DEF: 12, Range: 2, Damage: "1D4", Income: 50, Spawn: true},
		},
		Terrain: map[string]config.TerrainConfig{
			"plains":    {MovementCost: 1},
			"forest":    {MovementCost: 2},
			"hills":     {MovementCost: 2},
			"water":     {Passable: ptr(false)},
			"mountains": {Passable: ptr(false)},
		},
		Healing:     config.HealingConfig{PassiveRate: 2},
		SuddenDeath: config.SuddenDeathConfig{TurnThresholds: map[string]int{"small": 20}, ShrinkRate: 1},
		WinCond:     config.WinCondConfig{DominanceTurnsRequired: 3},
	})
	defer func() {
		LoadBalance(testBalance())
	}()

	legacyTroop, err := NewTroopFromBalance("t1", model.TroopMarine, "p1", hex.NewCoord(0, 0, 0))
	if err != nil {
		t.Fatalf("NewTroopFromBalance: %v", err)
	}
	if legacyTroop.VisionRange < legacyTroop.Mobility {
		t.Fatalf("legacy troop fallback vision %d should be >= mobility %d", legacyTroop.VisionRange, legacyTroop.Mobility)
	}
	legacyStructure, err := NewStructureFromBalance("s1", model.StructureOutpost, "p1", hex.NewCoord(0, 0, 0))
	if err != nil {
		t.Fatalf("NewStructureFromBalance: %v", err)
	}
	if legacyStructure.VisionRange <= 0 {
		t.Fatalf("expected legacy structure fallback vision > 0, got %d", legacyStructure.VisionRange)
	}
}

func testBalance() *config.BalanceData {
	return &config.BalanceData{
		Economy: config.EconomyConfig{StartingCoins: 1000, PassiveIncome: 100, StructureIncome: 50},
		Troops: map[string]config.TroopConfig{
			"marine":    {Cost: 100, HP: 10, ATK: 3, DEF: 14, Mobility: 3, Range: 1, Damage: "1D6+1", VisionRange: 4},
			"sniper":    {Cost: 150, HP: 6, ATK: 4, DEF: 11, Mobility: 2, Range: 3, Damage: "1D8", VisionRange: 5},
			"hoverbike": {Cost: 200, HP: 8, ATK: 4, DEF: 12, Mobility: 5, Range: 1, Damage: "1D8+1", VisionRange: 6},
			"mech":      {Cost: 350, HP: 12, ATK: 5, DEF: 10, Mobility: 1, Range: 3, Damage: "2D6+2", AntiStructureMultiplier: 2, VisionRange: 3},
		},
		Structures: map[string]config.StructureConfig{
			"outpost":        {HP: 8, ATK: 2, DEF: 12, Range: 2, Damage: "1D4", Income: 50, Spawn: true, VisionRange: 4},
			"command_center": {HP: 15, ATK: 4, DEF: 15, Range: 3, Damage: "1D6+2", Income: 50, Spawn: true, VisionRange: 5},
			"hq":             {HP: 20, ATK: 3, DEF: 16, Range: 2, Damage: "1D6", Income: 0, Spawn: true, VisionRange: 5},
		},
		NeutralMod: config.NeutralModConfig{ATKReduction: 2, DamageStepDown: 1},
		Terrain: map[string]config.TerrainConfig{
			"plains":    {MovementCost: 1},
			"forest":    {MovementCost: 2, DEFModifier: 2},
			"hills":     {MovementCost: 2, ATKModifier: 1, DEFModifier: 1},
			"water":     {Passable: ptr(false)},
			"mountains": {Passable: ptr(false)},
		},
		Healing:     config.HealingConfig{PassiveRate: 2},
		SuddenDeath: config.SuddenDeathConfig{TurnThresholds: map[string]int{"small": 20, "medium": 30, "large": 40}, ShrinkRate: 1},
		WinCond:     config.WinCondConfig{DominanceTurnsRequired: 3},
	}
}

func TestRecalculateVisibilityPerUnitAndStructure(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		WithStructure(model.StructureOutpost, "p1", hex.NewCoord(-4, 0, 4)).
		Build()

	// Recalculating with unchanged state reports no changes.
	if changed := RecalculateVisibility(gs); len(changed) != 0 {
		t.Fatalf("expected no visibility changes, got %v", changed)
	}

	p1Vis := gs.VisibilityFor("p1")
	if p1Vis == nil {
		t.Fatal("p1 visibility missing")
	}
	if !p1Vis.Visible[hex.NewCoord(0, 0, 0)] {
		t.Fatal("p1 own troop hex should be visible")
	}
	if !p1Vis.Visible[hex.NewCoord(4, 0, -4)] {
		t.Fatal("p1 should see hex at vision range 4 from troop")
	}
	if p1Vis.Visible[hex.NewCoord(5, -5, 0)] {
		t.Fatal("p1 should not see hex at distance 5 from marine")
	}
	if p1Vis.Visible[hex.NewCoord(6, -6, 0)] {
		t.Fatal("p1 should not see hidden p2 troop hex")
	}
	// Owned structure extends vision even if far from troops.
	if !p1Vis.Visible[hex.NewCoord(-4, 4, 0)] {
		t.Fatal("p1 visibility should include outpost's vision radius")
	}
	if !p1Vis.Explored[hex.NewCoord(4, 0, -4)] {
		t.Fatal("visible hexes should also be marked explored")
	}

	p2Vis := gs.VisibilityFor("p2")
	if p2Vis == nil || !p2Vis.Visible[hex.NewCoord(2, -2, 0)] {
		t.Fatal("p2 should see within its own vision")
	}
	if p2Vis.Visible[hex.NewCoord(0, 0, 0)] {
		t.Fatal("p2 should not see p1 at distance 6")
	}
}

func TestRecalculateVisibilityMemoryAndChangedTracking(t *testing.T) {
	gs := NewTestGame().
		WithMapSize(model.MapSizeMedium).
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		Build()

	oldEdge := hex.NewCoord(4, 0, -4)
	if !gs.VisibilityFor("p1").Visible[oldEdge] {
		t.Fatal("old edge should be visible initially")
	}

	gs.PlayerTroops("p1")[0].Hex = hex.NewCoord(0, -4, 4)
	changed := RecalculateVisibility(gs)
	if !changed["p1"] {
		t.Fatal("moving troop should mark p1 visibility changed")
	}
	if changed["p2"] {
		t.Fatal("p2 visibility should be unchanged")
	}
	p1Vis := gs.VisibilityFor("p1")
	if p1Vis.Visible[oldEdge] {
		t.Fatal("old edge should no longer be visible")
	}
	if !p1Vis.Explored[oldEdge] {
		t.Fatal("old edge should remain explored (terrain memory)")
	}
	if !p1Vis.Visible[hex.NewCoord(0, -4, 4)] || !p1Vis.Explored[hex.NewCoord(0, -4, 4)] {
		t.Fatal("new troop hex should be visible and explored")
	}
}

func TestFilteredForPlayerHidesEnemyTerrainAndStructures(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		WithStructure(model.StructureHQ, "p1", hex.NewCoord(-2, 0, 2)).
		WithStructure(model.StructureOutpost, "p2", hex.NewCoord(5, -5, 0)).
		WithStructure(model.StructureOutpost, "", hex.NewCoord(1, 0, -1)).
		Build()

	p1ID := troopIDForOwner(gs, "p1")
	p2ID := troopIDForOwner(gs, "p2")
	p1StructID := structureIDForOwner(gs, "p1")
	p2StructID := structureIDForOwner(gs, "p2")
	hiddenHex := hex.NewCoord(6, -6, 0)
	visibleNeutralHex := hex.NewCoord(1, 0, -1)

	filtered := gs.FilteredForPlayer("p1")
	if !filtered.FogEnabled {
		t.Fatal("filtered state should have fog_enabled=true")
	}
	if len(filtered.VisibleHexes) == 0 || len(filtered.ExploredHexes) == 0 {
		t.Fatal("filtered state should include visible/explored hex lists")
	}
	if filtered.Visibility != nil {
		t.Fatal("filtered state must not expose raw visibility map")
	}
	if _, ok := filtered.Troops[p1ID]; !ok {
		t.Fatal("p1 should see own troop")
	}
	if _, ok := filtered.Troops[p2ID]; ok {
		t.Fatal("p1 should not see hidden enemy troop")
	}
	if _, ok := filtered.Structures[p1StructID]; !ok {
		t.Fatal("p1 should always see own structure")
	}
	if _, ok := filtered.Structures[p2StructID]; ok {
		t.Fatal("p1 should not see hidden enemy structure")
	}
	// Neutral structure inside p1 vision is visible.
	foundNeutral := false
	for _, s := range filtered.Structures {
		if s.IsNeutral() && s.Hex == visibleNeutralHex {
			foundNeutral = true
		}
	}
	if !foundNeutral {
		t.Fatal("p1 should see neutral structure inside vision")
	}
	if _, ok := filtered.Terrain[hiddenHex]; ok {
		t.Fatal("p1 should not receive terrain for unexplored hex")
	}
	if _, ok := filtered.Terrain[hex.NewCoord(0, 0, 0)]; !ok {
		t.Fatal("p1 should receive terrain for explored hex")
	}
	if _, ok := filtered.Terrain[hex.NewCoord(0, 6, -6)]; ok {
		t.Fatal("p1 should not receive terrain for distant unexplored hex")
	}
	// Original state is untouched.
	if len(gs.Terrain) <= len(filtered.Terrain) {
		t.Fatal("filtering should not mutate original terrain map")
	}
	if gs.Visibility == nil || gs.VisibilityFor("p1") == nil {
		t.Fatal("filtering should not clear stored visibility")
	}

	// Hidden enemy becomes visible when p1 moves/extends vision.
	gs.PlayerTroops("p1")[0].Hex = hex.NewCoord(2, -2, 0)
	RecalculateVisibility(gs)
	filtered2 := gs.FilteredForPlayer("p1")
	if _, ok := filtered2.Troops[p2ID]; !ok {
		t.Fatal("p1 should see enemy once within vision")
	}
	if _, ok := filtered2.Structures[p2StructID]; !ok {
		t.Fatal("p1 should see enemy structure once within vision")
	}
}

func TestFilteredForPlayerKeepsExploredTerrainAfterSightLost(t *testing.T) {
	gs := NewTestGame().
		WithMapSize(model.MapSizeMedium).
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		Build()

	oldVisible := hex.NewCoord(4, 0, -4)
	gs.PlayerTroops("p1")[0].Hex = hex.NewCoord(-6, 0, 6)
	RecalculateVisibility(gs)

	filtered := gs.FilteredForPlayer("p1")
	if _, ok := filtered.Terrain[oldVisible]; !ok {
		t.Fatal("explored terrain should persist in filtered snapshot after leaving vision")
	}
	if filtered.Visibility == nil {
		// no-op; visibility field should be nil only on filtered
	}
	explored := false
	for _, c := range filtered.ExploredHexes {
		if c == oldVisible {
			explored = true
		}
	}
	if !explored {
		t.Fatal("old visible hex should be listed in explored_hexes")
	}
	for _, c := range filtered.VisibleHexes {
		if c == oldVisible {
			t.Fatal("old visible hex should not be listed in visible_hexes")
		}
	}
}

func TestFilteredForPlayerJSONOmitsRawVisibilityAndHasFogFields(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		Build()

	filtered := gs.FilteredForPlayer("p1")
	data, err := json.Marshal(filtered)
	if err != nil {
		t.Fatalf("marshal filtered: %v", err)
	}
	raw := string(data)
	if !strings.Contains(raw, `"fog_enabled":true`) {
		t.Fatalf("filtered JSON missing fog_enabled: %s", raw)
	}
	if !strings.Contains(raw, `"visible_hexes"`) || !strings.Contains(raw, `"explored_hexes"`) {
		t.Fatalf("filtered JSON missing fog hex lists: %s", raw)
	}
	if strings.Contains(raw, `"visibility"`) {
		t.Fatalf("filtered JSON must not include raw visibility: %s", raw)
	}

	// Raw serialization still persists visibility for restore.
	rawData, err := gs.Serialize()
	if err != nil {
		t.Fatalf("serialize raw: %v", err)
	}
	if !strings.Contains(string(rawData), `"visibility"`) {
		t.Fatalf("raw serialized state should persist visibility")
	}
	restored, err := DeserializeGameState(rawData)
	if err != nil {
		t.Fatalf("deserialize: %v", err)
	}
	if restored.VisibilityFor("p1") == nil || !restored.VisibilityFor("p1").Visible[hex.NewCoord(0, 0, 0)] {
		t.Fatal("deserialized state should restore visibility")
	}
}

func newTestEngineWithConns(t *testing.T, gs *GameState) (*Engine, *ws.Connection, *ws.Connection) {
	t.Helper()
	hub := ws.NewHub()
	p1 := &ws.Connection{PlayerID: "p1", SendChan: make(chan []byte, 64)}
	p2 := &ws.Connection{PlayerID: "p2", SendChan: make(chan []byte, 64)}
	hub.Register(p1)
	hub.Register(p2)
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	return NewEngine(ctx, gs, hub, nil), p1, p2
}

func readEnvelopes(t *testing.T, conn *ws.Connection) []ws.Envelope {
	t.Helper()
	var out []ws.Envelope
	for {
		select {
		case data := <-conn.SendChan:
			var env ws.Envelope
			if err := json.Unmarshal(data, &env); err != nil {
				t.Fatalf("unmarshal envelope: %v", err)
			}
			out = append(out, env)
		default:
			return out
		}
	}
}

func decodeState(t *testing.T, env ws.Envelope) *GameState {
	t.Helper()
	if env.Type != ws.MsgGameState {
		t.Fatalf("expected game_state envelope, got %q", env.Type)
	}
	var gs GameState
	if err := json.Unmarshal(env.Data, &gs); err != nil {
		t.Fatalf("unmarshal game_state: %v (%s)", err, string(env.Data))
	}
	return &gs
}

func TestBroadcastFullStateFiltersPerPlayer(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		WithStructure(model.StructureOutpost, "p1", hex.NewCoord(1, -1, 0)).
		Build()
	engine, p1Conn, p2Conn := newTestEngineWithConns(t, gs)

	engine.broadcastFullState()

	p1Envs := readEnvelopes(t, p1Conn)
	p2Envs := readEnvelopes(t, p2Conn)
	if len(p1Envs) != 1 || len(p2Envs) != 1 {
		t.Fatalf("expected one snapshot per player, got p1=%d p2=%d", len(p1Envs), len(p2Envs))
	}
	p1State := decodeState(t, p1Envs[0])
	p2State := decodeState(t, p2Envs[0])

	p1ID := troopIDForOwner(gs, "p1")
	p2ID := troopIDForOwner(gs, "p2")
	if !p1State.FogEnabled || !p2State.FogEnabled {
		t.Fatal("snapshots should be fog-enabled")
	}
	if _, ok := p1State.Troops[p1ID]; !ok {
		t.Fatal("p1 snapshot missing own troop")
	}
	if _, ok := p1State.Troops[p2ID]; ok {
		t.Fatal("p1 snapshot leaked hidden enemy troop")
	}
	if _, ok := p2State.Troops[p2ID]; !ok {
		t.Fatal("p2 snapshot missing own troop")
	}
	if _, ok := p2State.Troops[p1ID]; ok {
		t.Fatal("p2 snapshot leaked hidden enemy troop")
	}
	if _, ok := p1State.Terrain[hex.NewCoord(6, -6, 0)]; ok {
		t.Fatal("p1 snapshot leaked unexplored terrain")
	}
	if _, ok := p2State.Terrain[hex.NewCoord(0, 0, 0)]; ok {
		t.Fatal("p2 snapshot leaked unexplored terrain")
	}
}

func TestBroadcastDeltasHidesMoveInFogAndSendsSnapshot(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		Build()
	engine, p1Conn, p2Conn := newTestEngineWithConns(t, gs)
	p1ID := troopIDForOwner(gs, "p1")

	result := ExecuteMove(gs, "p1", p1ID, hex.NewCoord(1, 0, -1))
	if !result.Ack {
		t.Fatalf("move rejected: %+v", result.Error)
	}
	engine.broadcastDeltas(result)

	p1Envs := readEnvelopes(t, p1Conn)
	p2Envs := readEnvelopes(t, p2Conn)

	var p1SawMove, p1SawSnapshot bool
	for _, env := range p1Envs {
		if env.Type == ws.MsgTroopMoved {
			p1SawMove = true
		}
		if env.Type == ws.MsgGameState {
			p1SawSnapshot = true
		}
	}
	if !p1SawMove || !p1SawSnapshot {
		t.Fatalf("p1 should get own move delta and snapshot, got %d msgs", len(p1Envs))
	}

	var p2SawMove, p2SawSnapshot bool
	var p2Snapshot *GameState
	for _, env := range p2Envs {
		if env.Type == ws.MsgTroopMoved {
			p2SawMove = true
		}
		if env.Type == ws.MsgGameState {
			p2SawSnapshot = true
			p2Snapshot = decodeState(t, env)
		}
	}
	if p2SawMove {
		t.Fatal("p2 must not receive a move delta for a hidden enemy move")
	}
	if !p2SawSnapshot || p2Snapshot == nil {
		t.Fatal("p2 should still receive a filtered snapshot")
	}
	if _, ok := p2Snapshot.Troops[p1ID]; ok {
		t.Fatal("p2 snapshot should still hide p1 troop")
	}
}

func TestBroadcastDeltasSendsVisibleEnemyMove(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(3, -3, 0), true).
		Build()
	engine, p1Conn, p2Conn := newTestEngineWithConns(t, gs)
	p1ID := troopIDForOwner(gs, "p1")

	result := ExecuteMove(gs, "p1", p1ID, hex.NewCoord(1, 0, -1))
	if !result.Ack {
		t.Fatalf("move rejected: %+v", result.Error)
	}
	engine.broadcastDeltas(result)

	_ = readEnvelopes(t, p1Conn)
	p2Envs := readEnvelopes(t, p2Conn)
	var sawMove bool
	var snapshot *GameState
	for _, env := range p2Envs {
		if env.Type == ws.MsgTroopMoved {
			sawMove = true
		}
		if env.Type == ws.MsgGameState {
			snapshot = decodeState(t, env)
		}
	}
	if !sawMove {
		t.Fatal("p2 should receive move delta for visible enemy move")
	}
	if snapshot == nil || snapshot.Troops[p1ID] == nil {
		t.Fatal("p2 snapshot should include visible enemy at new position")
	}
	if snapshot.Troops[p1ID].Hex != hex.NewCoord(1, 0, -1) {
		t.Fatalf("unexpected p1 troop hex in snapshot: %v", snapshot.Troops[p1ID].Hex)
	}
}

func TestEngineSendFullStateIsPlayerSpecific(t *testing.T) {
	gs := NewTestGame().
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p2", model.TroopMarine, hex.NewCoord(6, -6, 0), true).
		Build()
	engine, p1Conn, p2Conn := newTestEngineWithConns(t, gs)
	engine.sendFullState("p1")

	p1Envs := readEnvelopes(t, p1Conn)
	p2Envs := readEnvelopes(t, p2Conn)
	if len(p1Envs) != 1 || len(p2Envs) != 0 {
		t.Fatalf("sendFullState should only target requested player, got p1=%d p2=%d", len(p1Envs), len(p2Envs))
	}
	state := decodeState(t, p1Envs[0])
	if state.Troops[troopIDForOwner(gs, "p2")] != nil {
		t.Fatal("sendFullState leaked hidden enemy")
	}
}

type decodedEnvelope struct {
	Type string
	Data json.RawMessage
}

func decodeRawEnvelopes(t *testing.T, conn *ws.Connection) []decodedEnvelope {
	t.Helper()
	var out []decodedEnvelope
	for {
		select {
		case data := <-conn.SendChan:
			var env struct {
				Type string          `json:"type"`
				Data json.RawMessage `json:"data"`
			}
			if err := json.Unmarshal(data, &env); err != nil {
				t.Fatalf("unmarshal envelope: %v", err)
			}
			out = append(out, decodedEnvelope{Type: env.Type, Data: env.Data})
		default:
			return out
		}
	}
}

func TestBroadcastDeltasDeliversLoneEnemyTroopDestroyedToVictim(t *testing.T) {
	build := func() *GameState {
		gs := NewTestGame().
			WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
			WithTroop("p2", model.TroopMarine, hex.NewCoord(1, -1, 0), true).
			Build()
		p1ID := troopIDForOwner(gs, "p1")
		p2ID := troopIDForOwner(gs, "p2")
		gs.Troops[p1ID].ATK = 100
		gs.Troops[p2ID].DEF = 0
		gs.Troops[p2ID].CurrentHP = 1
		gs.Troops[p2ID].MaxHP = 1
		return gs
	}

	var (
		engine *Engine
		gs     *GameState
		p2Conn *ws.Connection
		p2ID   string
		result *ActionResult
	)
	for seed := int64(1); seed <= 200; seed++ {
		candidate := build()
		candEngine, _, candP2 := newTestEngineWithConns(t, candidate)
		candP2ID := troopIDForOwner(candidate, "p2")
		p1ID := troopIDForOwner(candidate, "p1")
		candResult := ExecuteAttack(candidate, dice.NewRoller(seed), "p1", p1ID, hex.NewCoord(1, -1, 0))
		if !candResult.Ack {
			continue
		}
		var killed bool
		for i, delta := range candResult.Deltas {
			if candResult.DeltaTypes[i] == ws.MsgTroopDestroyed {
				if d, ok := delta.(*ws.TroopDestroyedData); ok && d.UnitID == candP2ID {
					killed = true
				}
			}
		}
		if killed {
			engine, gs, p2Conn, p2ID, result = candEngine, candidate, candP2, candP2ID, candResult
			break
		}
	}
	if result == nil {
		t.Fatal("could not find a seed that kills the lone defender")
	}

	engine.broadcastDeltas(result)

	// The victim's only vision source just died, so post-action visibility no
	// longer contains the hex. The pre-action snapshot must keep the deltas.
	if len(gs.VisibilityFor("p2").Visible) != 0 {
		t.Fatalf("expected p2 visibility to be empty after lone troop death, got %v", gs.VisibilityFor("p2").Visible)
	}

	envs := decodeRawEnvelopes(t, p2Conn)
	var sawCombat, sawDestroyed bool
	for _, env := range envs {
		switch env.Type {
		case ws.MsgCombatResult:
			sawCombat = true
		case ws.MsgTroopDestroyed:
			var d ws.TroopDestroyedData
			if err := json.Unmarshal(env.Data, &d); err != nil {
				t.Fatalf("unmarshal troop_destroyed: %v", err)
			}
			if d.UnitID == p2ID {
				sawDestroyed = true
			}
		}
	}
	if !sawCombat {
		t.Fatal("victim should still receive MsgCombatResult")
	}
	if !sawDestroyed {
		t.Fatal("victim should still receive MsgTroopDestroyed when their lone troop dies")
	}
}

func TestBroadcastDeltasDeliversLoneOwnedStructureCaptureToFormerOwner(t *testing.T) {
	build := func() *GameState {
		gs := NewTestGame().
			WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
			WithStructure(model.StructureOutpost, "p2", hex.NewCoord(1, -1, 0)).
			Build()
		p1ID := troopIDForOwner(gs, "p1")
		gs.Troops[p1ID].ATK = 100
		p2StructID := structureIDForOwner(gs, "p2")
		gs.Structures[p2StructID].DEF = 0
		gs.Structures[p2StructID].CurrentHP = 1
		gs.Structures[p2StructID].MaxHP = 8
		return gs
	}

	var (
		engine   *Engine
		p2Conn   *ws.Connection
		structID string
		result   *ActionResult
	)
	for seed := int64(1); seed <= 200; seed++ {
		candidate := build()
		candEngine, _, candP2 := newTestEngineWithConns(t, candidate)
		p1ID := troopIDForOwner(candidate, "p1")
		candStructID := structureIDForOwner(candidate, "p2")
		candResult := ExecuteAttack(candidate, dice.NewRoller(seed), "p1", p1ID, hex.NewCoord(1, -1, 0))
		if !candResult.Ack {
			continue
		}
		captured := false
		for i, delta := range candResult.Deltas {
			if candResult.DeltaTypes[i] == ws.MsgStructureAttacked {
				if d, ok := delta.(*ws.StructureAttackedData); ok && d.Captured {
					captured = true
				}
			}
		}
		if captured {
			engine, p2Conn, structID, result = candEngine, candP2, candStructID, candResult
			break
		}
	}
	if result == nil {
		t.Fatal("could not find a seed that captures the lone structure")
	}

	engine.broadcastDeltas(result)
	envs := decodeRawEnvelopes(t, p2Conn)
	var sawAttacked bool
	for _, env := range envs {
		if env.Type != ws.MsgStructureAttacked {
			continue
		}
		var d ws.StructureAttackedData
		if err := json.Unmarshal(env.Data, &d); err != nil {
			t.Fatalf("unmarshal structure_attacked: %v", err)
		}
		if d.StructureID == structID && d.Captured && d.NewOwner == "p1" {
			sawAttacked = true
		}
	}
	if !sawAttacked {
		t.Fatal("former owner should still receive MsgStructureAttacked for their lone captured structure")
	}
}

func TestBroadcastTurnStartFiltersHiddenEnemyEvents(t *testing.T) {
	gs := NewTestGame().
		WithMapSize(model.MapSizeMedium).
		WithTurn(31). // medium sudden-death threshold is 30 -> storm damages
		WithTroop("p1", model.TroopMarine, hex.NewCoord(0, 0, 0), true).
		WithTroop("p1", model.TroopMarine, hex.NewCoord(10, -9, -1), true).
		WithTroop("p1", model.TroopMarine, hex.NewCoord(-10, 10, 0), true).
		WithStructure(model.StructureOutpost, "p1", hex.NewCoord(-2, 0, 2)).
		WithStructure(model.StructureOutpost, "p1", hex.NewCoord(5, -4, -1)).
		WithStructure(model.StructureHQ, "p2", hex.NewCoord(7, -7, 0)).
		Build()

	hiddenHealedID := "unit_0_0_0"
	visibleHealedID := "unit_10_-9_-1"
	hiddenKilledID := "unit_-10_10_0"
	hiddenRegenID := "struct_-2_0_2"
	visibleRegenID := "struct_5_-4_-1"

	gs.Troops[hiddenHealedID].CurrentHP = 5
	gs.Troops[visibleHealedID].CurrentHP = 5
	gs.Troops[hiddenKilledID].CurrentHP = 1
	gs.Structures[hiddenRegenID].CurrentHP = 2
	gs.Structures[visibleRegenID].CurrentHP = 2

	// Confirm the hidden units really are invisible to p2 before the turn.
	p2Vis := gs.VisibilityFor("p2")
	for _, pos := range []hex.Coord{
		hex.NewCoord(0, 0, 0),
		hex.NewCoord(-10, 10, 0),
		hex.NewCoord(-2, 0, 2),
	} {
		if p2Vis.Visible[pos] {
			t.Fatalf("test setup: p2 should not see %v", pos)
		}
	}
	if !p2Vis.Visible[hex.NewCoord(10, -9, -1)] || !p2Vis.Visible[hex.NewCoord(5, -4, -1)] {
		t.Fatal("test setup: p2 should see the visible p1 units/outpost")
	}

	engine, p1Conn, p2Conn := newTestEngineWithConns(t, gs)
	turnStart := RunTurnStart(gs, dice.NewRoller(42))
	engine.broadcastDeltas(&ActionResult{
		Ack:        true,
		Deltas:     []interface{}{turnStart},
		DeltaTypes: []string{ws.MsgTurnStart},
	})

	decodeTurnStart := func(conn *ws.Connection) *ws.TurnStartData {
		t.Helper()
		var data *ws.TurnStartData
		for _, env := range decodeRawEnvelopes(t, conn) {
			if env.Type != ws.MsgTurnStart {
				continue
			}
			var ts ws.TurnStartData
			if err := json.Unmarshal(env.Data, &ts); err != nil {
				t.Fatalf("unmarshal turn_start: %v", err)
			}
			data = &ts
		}
		if data == nil {
			t.Fatal("missing turn_start message")
		}
		return data
	}

	p1Turn := decodeTurnStart(p1Conn)
	p2Turn := decodeTurnStart(p2Conn)

	containsHealed := func(ts *ws.TurnStartData, id string) bool {
		for _, h := range ts.HealedUnits {
			if h.UnitID == id {
				return true
			}
		}
		return false
	}
	containsRegen := func(ts *ws.TurnStartData, id string) bool {
		for _, r := range ts.StructureRegens {
			if r.StructureID == id {
				return true
			}
		}
		return false
	}
	containsStorm := func(ts *ws.TurnStartData, id string) bool {
		for _, d := range ts.SuddenDeathDamages {
			if d.UnitID == id {
				return true
			}
		}
		return false
	}

	// Active player p1 owns everything and must see all their own events.
	if !containsHealed(p1Turn, hiddenHealedID) || !containsHealed(p1Turn, visibleHealedID) {
		t.Fatalf("p1 should receive own healed units, got %+v", p1Turn.HealedUnits)
	}
	if !containsRegen(p1Turn, hiddenRegenID) || !containsRegen(p1Turn, visibleRegenID) {
		t.Fatalf("p1 should receive own structure regens, got %+v", p1Turn.StructureRegens)
	}
	if !containsStorm(p1Turn, hiddenKilledID) || !containsStorm(p1Turn, visibleHealedID) {
		t.Fatalf("p1 should receive own sudden-death casualties, got %+v", p1Turn.SuddenDeathDamages)
	}

	// Opponent p2 sees only visible enemy effects; hidden ones are stripped.
	if containsHealed(p2Turn, hiddenHealedID) {
		t.Fatalf("p2 leaked hidden enemy healed unit: %+v", p2Turn.HealedUnits)
	}
	if !containsHealed(p2Turn, visibleHealedID) {
		t.Fatalf("p2 should preserve visible enemy healed unit, got %+v", p2Turn.HealedUnits)
	}
	if containsRegen(p2Turn, hiddenRegenID) {
		t.Fatalf("p2 leaked hidden enemy structure regen: %+v", p2Turn.StructureRegens)
	}
	if !containsRegen(p2Turn, visibleRegenID) {
		t.Fatalf("p2 should preserve visible enemy structure regen, got %+v", p2Turn.StructureRegens)
	}
	if containsStorm(p2Turn, hiddenKilledID) {
		t.Fatalf("p2 leaked hidden enemy sudden-death casualty: %+v", p2Turn.SuddenDeathDamages)
	}
	if !containsStorm(p2Turn, visibleHealedID) {
		t.Fatalf("p2 should preserve visible enemy sudden-death damage, got %+v", p2Turn.SuddenDeathDamages)
	}
}
