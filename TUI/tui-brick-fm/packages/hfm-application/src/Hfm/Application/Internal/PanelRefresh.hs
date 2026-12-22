{-# LANGUAGE GADTs #-}

module Hfm.Application.Internal.PanelRefresh
  ( finish
  , finishSelecting
  , refreshAll
  , resumeRefresh
  , toggleHidden
  ) where

import Hfm.Application.Program
import Hfm.Application.State
import Hfm.Application.Status (Status)

refreshAll :: AppState -> Program (AppState, Lifecycle)
refreshAll state = refreshWith (stShowHidden state) Nothing state

toggleHidden :: AppState -> Program (AppState, Lifecycle)
toggleHidden state = refreshWith (not (stShowHidden state)) Nothing state

refreshWith :: Bool -> Maybe FilePath -> AppState -> Program (AppState, Lifecycle)
refreshWith showHidden preferred state = Await (ReadEntries showHidden (panelPath (stLeft state)))
  (Working state (Refreshing showHidden preferred RefreshingLeftPanel))

resumeRefresh :: AppState -> Bool -> Maybe FilePath -> RefreshStep response -> response -> Program (AppState, Lifecycle)
resumeRefresh state showHidden preferred RefreshingLeftPanel left =
  Await (ReadEntries showHidden (panelPath (stRight state)))
    (Working state (Refreshing showHidden preferred (RefreshingRightPanel left)))
resumeRefresh state showHidden preferred (RefreshingRightPanel left) right = continue (state
  { stLeft = refreshPanel left (preferredFor LeftSide) (stLeft state)
  , stRight = refreshPanel right (preferredFor RightSide) (stRight state)
  , stShowHidden = showHidden
  })
  where
    preferredFor side
      | stActive state == side = preferred
      | otherwise = Nothing

finish :: Status -> AppState -> Program (AppState, Lifecycle)
finish status state = refreshAll (state { stMode = Browse, stStatus = status })

-- | Like 'finish', but select the named entry in the active panel if it is visible.
finishSelecting :: FilePath -> Status -> AppState -> Program (AppState, Lifecycle)
finishSelecting name status state = refreshWith (stShowHidden state) (Just name)
  (state { stMode = Browse, stStatus = status })
