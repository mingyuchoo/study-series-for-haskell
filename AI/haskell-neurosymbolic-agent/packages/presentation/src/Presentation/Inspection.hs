module Presentation.Inspection
  ( Alteration (..)
  , Due (..)
  , Inspection (..)
  , initial
  , noted
  , rested
  , owes
  , answered
  , settled
  , briefed
  , halted
  ) where

import Data.List (nub)
import Data.Maybe (isJust)
import Data.Text (Text)
import Presentation.Command (Checking)
import Presentation.Command qualified as Command
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.PropertyTest qualified as PropertyTest
import Reasoning.Repair (Repair)
import Reasoning.Repair qualified as Repair

data Alteration
  = Unaltered
  | Altered
  deriving stock (Eq, Show)

data Due
  = Settled
  | CheckDue
  deriving stock (Eq, Show)

data Inspection = Inspection
  { checking :: Checking
  , check :: Maybe ProjectCheck.Command
  , runner :: Maybe PropertyTest.Runner
  , alteration :: Alteration
  , changed :: [Text]
  , due :: Due
  , briefing :: Maybe Text
  , mending :: Maybe Repair.Limit
  , repair :: Repair
  , mend :: Maybe (Int, Int)
  , proved :: Maybe (Text, Text)
  }

initial :: Inspection
initial =
  Inspection
    { checking = Command.CheckStated
    , check = Nothing
    , runner = Nothing
    , alteration = Unaltered
    , changed = []
    , due = Settled
    , briefing = Nothing
    , mending = Nothing
    , repair = Repair.idle
    , mend = Nothing
    , proved = Nothing
    }

noted :: Alteration -> [Text] -> Inspection -> Inspection
noted seen paths inspection =
  inspection
    { alteration = max' inspection.alteration seen
    , changed = nub (inspection.changed <> paths)
    }
  where
    max' earlier later
      | Altered `elem` [earlier, later] = Altered
      | otherwise = Unaltered

rested :: Inspection -> Inspection
rested inspection = inspection {alteration = Unaltered, changed = []}

owes :: Inspection -> Due
owes inspection
  | inspection.alteration == Altered && isJust inspection.check = CheckDue
  | otherwise = Settled

answered :: Inspection -> Inspection
answered inspection = (rested inspection) {due = owes inspection}

settled :: Inspection -> Inspection
settled inspection = inspection {due = Settled}

briefed :: Maybe Text -> Inspection -> Inspection
briefed briefing inspection = inspection {briefing}

halted :: Inspection -> Inspection
halted inspection = inspection {repair = Repair.idle, mend = Nothing}
