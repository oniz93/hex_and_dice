package game

import (
	"sort"

	"github.com/teomiscia/hexbattle/internal/hex"
	"github.com/teomiscia/hexbattle/internal/model"
	"github.com/teomiscia/hexbattle/internal/ws"
)

// VisibilityState stores what a player currently sees and has explored.
// Explored is monotonic terrain memory that survives losing sight of a hex.
type VisibilityState struct {
	Visible  map[hex.Coord]bool `json:"visible"`
	Explored map[hex.Coord]bool `json:"explored"`
}

// VisibilityFor returns the stored visibility state for a player, or nil.
func (gs *GameState) VisibilityFor(playerID string) *VisibilityState {
	if gs.Visibility == nil {
		return nil
	}
	return gs.Visibility[playerID]
}

// IsHexVisibleTo returns true if the player can currently see the hex.
// If visibility has not been computed yet this conservatively returns false.
func (gs *GameState) IsHexVisibleTo(playerID string, pos hex.Coord) bool {
	vis := gs.VisibilityFor(playerID)
	if vis == nil {
		return false
	}
	return vis.Visible[pos]
}

// RecalculateVisibility recomputes every player's current union of vision
// from all living owned troops and structures. Explored hexes accumulate.
// Returns a map of player IDs whose visible or explored sets changed.
func RecalculateVisibility(gs *GameState) map[string]bool {
	changed := make(map[string]bool)
	if gs.Grid == nil {
		gs.Grid = hex.NewGrid(gs.MapSize.Radius())
	}
	if gs.Visibility == nil {
		gs.Visibility = make(map[string]*VisibilityState)
	}

	for _, player := range gs.Players {
		if player.ID == "" {
			continue
		}
		state := gs.Visibility[player.ID]
		if state == nil {
			state = &VisibilityState{}
			gs.Visibility[player.ID] = state
		}

		newVisible := make(map[hex.Coord]bool)
		addVision := func(center hex.Coord, vision int) {
			if vision < 1 {
				vision = 1
			}
			for _, c := range gs.Grid.HexesInRange(center, vision) {
				newVisible[c] = true
			}
		}

		for _, troop := range gs.Troops {
			if troop == nil || troop.OwnerID != player.ID || !troop.IsAlive() {
				continue
			}
			addVision(troop.Hex, EffectiveTroopVision(troop))
		}
		for _, structure := range gs.Structures {
			if structure == nil || structure.OwnerID != player.ID || !structure.IsAlive() {
				continue
			}
			addVision(structure.Hex, EffectiveStructureVision(structure))
		}

		newExplored := make(map[hex.Coord]bool, len(state.Explored)+len(newVisible))
		for c := range state.Explored {
			newExplored[c] = true
		}
		for c := range newVisible {
			newExplored[c] = true
		}

		if !coordSetEqual(state.Visible, newVisible) || !coordSetEqual(state.Explored, newExplored) {
			changed[player.ID] = true
		}
		state.Visible = newVisible
		state.Explored = newExplored
	}

	return changed
}

func coordSetEqual(a, b map[hex.Coord]bool) bool {
	if len(a) != len(b) {
		return false
	}
	for c, ok := range a {
		if !ok {
			continue
		}
		if !b[c] {
			return false
		}
	}
	return true
}

func sortedCoords(set map[hex.Coord]bool) []hex.Coord {
	coords := make([]hex.Coord, 0, len(set))
	for c, ok := range set {
		if ok {
			coords = append(coords, c)
		}
	}
	sort.Slice(coords, func(i, j int) bool {
		if coords[i].Q != coords[j].Q {
			return coords[i].Q < coords[j].Q
		}
		if coords[i].R != coords[j].R {
			return coords[i].R < coords[j].R
		}
		return coords[i].S < coords[j].S
	})
	return coords
}

func cloneVisibility(v *VisibilityState) *VisibilityState {
	if v == nil {
		return nil
	}
	out := &VisibilityState{
		Visible:  make(map[hex.Coord]bool, len(v.Visible)),
		Explored: make(map[hex.Coord]bool, len(v.Explored)),
	}
	for c, ok := range v.Visible {
		if ok {
			out.Visible[c] = true
		}
	}
	for c, ok := range v.Explored {
		if ok {
			out.Explored[c] = true
		}
	}
	return out
}

// snapshotVisibility deep-copies every player's visibility so pre-action
// visibility can be consulted after RecalculateVisibility runs.
func snapshotVisibility(gs *GameState) map[string]*VisibilityState {
	out := make(map[string]*VisibilityState, len(gs.Visibility))
	for playerID, vis := range gs.Visibility {
		out[playerID] = cloneVisibility(vis)
	}
	return out
}

func visibleIn(vis *VisibilityState, pos hex.Coord) bool {
	return vis != nil && vis.Visible[pos]
}

type turnStartEntity struct {
	ownerID string
	pos     hex.Coord
}

type turnStartMeta struct {
	troops     map[string]turnStartEntity
	structures map[string]turnStartEntity
}

func captureTurnStartMeta(gs *GameState) *turnStartMeta {
	meta := &turnStartMeta{
		troops:     make(map[string]turnStartEntity, len(gs.Troops)),
		structures: make(map[string]turnStartEntity, len(gs.Structures)),
	}
	for id, troop := range gs.Troops {
		if troop == nil {
			continue
		}
		meta.troops[id] = turnStartEntity{ownerID: troop.OwnerID, pos: troop.Hex}
	}
	for id, structure := range gs.Structures {
		if structure == nil {
			continue
		}
		meta.structures[id] = turnStartEntity{ownerID: structure.OwnerID, pos: structure.Hex}
	}
	return meta
}

func (gs *GameState) turnStartEntityVisible(
	playerID string,
	prevVis *VisibilityState,
	meta *turnStartMeta,
	id string,
	isTroop bool,
) bool {
	var entity turnStartEntity
	found := false
	if meta != nil {
		if isTroop {
			entity, found = meta.troops[id]
		} else {
			entity, found = meta.structures[id]
		}
	}
	if !found {
		if isTroop {
			if troop := gs.Troops[id]; troop != nil {
				entity = turnStartEntity{ownerID: troop.OwnerID, pos: troop.Hex}
				found = true
			}
		} else if structure := gs.Structures[id]; structure != nil {
			entity = turnStartEntity{ownerID: structure.OwnerID, pos: structure.Hex}
			found = true
		}
	}
	if !found {
		return false
	}
	if entity.ownerID == playerID {
		return true
	}
	return visibleIn(gs.VisibilityFor(playerID), entity.pos) || visibleIn(prevVis, entity.pos)
}

// FilteredTurnStartForPlayer strips healed/regen/sudden-death entries for
// entities that are hidden from playerID. Owners always see their own effects
// and visible enemy effects are preserved.
func (gs *GameState) FilteredTurnStartForPlayer(playerID string, data *ws.TurnStartData, prevVis *VisibilityState) *ws.TurnStartData {
	if data == nil {
		return nil
	}
	out := *data
	meta := gs.turnStartMeta

	out.HealedUnits = make([]ws.HealedUnit, 0, len(data.HealedUnits))
	for _, h := range data.HealedUnits {
		if gs.turnStartEntityVisible(playerID, prevVis, meta, h.UnitID, true) {
			out.HealedUnits = append(out.HealedUnits, h)
		}
	}

	out.StructureRegens = make([]ws.StructureRegen, 0, len(data.StructureRegens))
	for _, r := range data.StructureRegens {
		if gs.turnStartEntityVisible(playerID, prevVis, meta, r.StructureID, false) {
			out.StructureRegens = append(out.StructureRegens, r)
		}
	}

	out.SuddenDeathDamages = make([]ws.SuddenDeathDamage, 0, len(data.SuddenDeathDamages))
	for _, d := range data.SuddenDeathDamages {
		if gs.turnStartEntityVisible(playerID, prevVis, meta, d.UnitID, true) {
			out.SuddenDeathDamages = append(out.SuddenDeathDamages, d)
		}
	}
	return &out
}

// FilteredForPlayer returns a deep-enough copy of the state as seen by
// playerID. Own troops/structures are always present, enemy/neutral entities
// are only present on currently visible hexes, and terrain is limited to
// explored hexes (terrain memory). Raw visibility state is stripped and
// replaced by fog_enabled/visible_hexes/explored_hexes.
func (gs *GameState) FilteredForPlayer(playerID string) *GameState {
	vis := gs.VisibilityFor(playerID)
	if vis == nil {
		vis = &VisibilityState{
			Visible:  map[hex.Coord]bool{},
			Explored: map[hex.Coord]bool{},
		}
	}

	out := *gs
	out.Visibility = nil
	out.Grid = gs.Grid
	out.FogEnabled = true
	out.VisibleHexes = sortedCoords(vis.Visible)
	out.ExploredHexes = sortedCoords(vis.Explored)

	out.Terrain = make(map[hex.Coord]model.TerrainType, len(vis.Explored))
	for c := range vis.Explored {
		if t, ok := gs.Terrain[c]; ok {
			out.Terrain[c] = t
		} else {
			out.Terrain[c] = model.TerrainPlains
		}
	}

	out.Troops = make(map[string]*model.Troop)
	for id, troop := range gs.Troops {
		if troop == nil {
			continue
		}
		if troop.OwnerID == playerID || vis.Visible[troop.Hex] {
			copyTroop := *troop
			out.Troops[id] = &copyTroop
		}
	}

	out.Structures = make(map[string]*model.Structure)
	for id, structure := range gs.Structures {
		if structure == nil {
			continue
		}
		if structure.OwnerID == playerID || vis.Visible[structure.Hex] {
			copyStructure := *structure
			out.Structures[id] = &copyStructure
		}
	}

	return &out
}

// deltaVisibleToPlayer reports whether a delta can be delivered to a player
// without leaking hidden positions or hidden units. prevVis is the visibility
// snapshot captured before the action/recalculation so ownership/destruction
// events are still delivered when a player's last vision source disappears.
func (gs *GameState) deltaVisibleToPlayer(playerID, msgType string, delta interface{}, prevVis *VisibilityState) bool {
	curVis := gs.VisibilityFor(playerID)
	isVisible := func(pos hex.Coord) bool {
		return visibleIn(curVis, pos) || visibleIn(prevVis, pos)
	}

	switch msgType {
	case ws.MsgTroopMoved:
		d, ok := delta.(*ws.TroopMovedData)
		if !ok || d == nil {
			return false
		}
		if t := gs.Troops[d.UnitID]; t != nil && t.OwnerID == playerID {
			return true
		}
		from := hex.NewCoord(d.FromQ, d.FromR, d.FromS)
		to := hex.NewCoord(d.ToQ, d.ToR, d.ToS)
		// Both endpoints must have been visible in the same visibility window.
		if visibleIn(curVis, from) && visibleIn(curVis, to) {
			return true
		}
		return visibleIn(prevVis, from) && visibleIn(prevVis, to)

	case ws.MsgTroopPurchased:
		d, ok := delta.(*ws.TroopPurchasedData)
		if !ok || d == nil {
			return false
		}
		if d.Owner == playerID {
			return true
		}
		return isVisible(hex.NewCoord(d.HexQ, d.HexR, d.HexS))

	case ws.MsgTroopDestroyed:
		d, ok := delta.(*ws.TroopDestroyedData)
		if !ok || d == nil {
			return false
		}
		return isVisible(hex.NewCoord(d.HexQ, d.HexR, d.HexS))

	case ws.MsgStructureAttacked:
		d, ok := delta.(*ws.StructureAttackedData)
		if !ok || d == nil {
			return false
		}
		if s := gs.Structures[d.StructureID]; s != nil {
			if s.OwnerID == playerID || isVisible(s.Hex) {
				return true
			}
		}
		if t := gs.Troops[d.AttackerID]; t != nil {
			if t.OwnerID == playerID || isVisible(t.Hex) {
				return true
			}
		}
		return false

	case ws.MsgStructureFires:
		d, ok := delta.(*ws.StructureFiresData)
		if !ok || d == nil {
			return false
		}
		if s := gs.Structures[d.StructureID]; s != nil {
			if s.OwnerID == playerID || isVisible(s.Hex) {
				return true
			}
		}
		if t := gs.Troops[d.TargetID]; t != nil {
			if t.OwnerID == playerID || isVisible(t.Hex) {
				return true
			}
		}
		return false

	case ws.MsgTurnStart:
		// Turn start data is filtered per player before delivery.
		return false

	case ws.MsgCombatResult:
		// Combat results carry no coordinates; each side owns one of the units
		// involved and already knows the engagement happened.
		return true

	default:
		return true
	}
}
