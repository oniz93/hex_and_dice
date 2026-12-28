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
// without leaking hidden positions or hidden units. Deltas without positional
// information (turn_start, game_over, combat involving that player's unit)
// are delivered as before; positional deltas require visibility or ownership.
func (gs *GameState) deltaVisibleToPlayer(playerID, msgType string, delta interface{}) bool {
	vis := gs.VisibilityFor(playerID)
	isVisible := func(pos hex.Coord) bool {
		return vis != nil && vis.Visible[pos]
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
		return isVisible(from) && isVisible(to)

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

	case ws.MsgCombatResult:
		// Combat results carry no coordinates; each side owns one of the units
		// involved and already knows the engagement happened.
		return true

	default:
		return true
	}
}
