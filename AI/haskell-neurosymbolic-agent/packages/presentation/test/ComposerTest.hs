module ComposerTest
  ( tests
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Composer (Composer (..))
import Presentation.Composer qualified as Composer
import Presentation.Editor qualified as Editor
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

written :: Text -> Composer -> Composer
written text = Composer.edit (const (Editor.ofText text))

line :: Composer -> Text
line composer = Editor.contents composer.editor

tests :: [TestTree]
tests =
  [ testCase "sending remembers the line once and clears it" $ do
      let first = Composer.sent (written "one" Composer.initial)
          again = Composer.sent (written "one" first)
          blank = Composer.sent (written "   " again)
          second = Composer.sent (written "two" blank)
      assertEqual "cleared" Text.empty (line first)
      assertEqual "remembered" ["one"] first.history
      assertEqual "not twice in a row" ["one"] again.history
      assertEqual "blank lines are not kept" ["one"] blank.history
      assertEqual "newest first" ["two", "one"] second.history
  , testCase "recall walks the history and returns to an empty line" $ do
      let kept = Composer.loaded ["two", "one"] Composer.initial
          newest = Composer.recalled 1 kept
          oldest = Composer.recalled 1 newest
          held = Composer.recalled 1 oldest
          back = Composer.recalled (-1) (Composer.recalled (-1) held)
          edited = Composer.edit (`Editor.insert` '!') newest
      assertEqual "newest" "two" (line newest)
      assertEqual "older" "one" (line oldest)
      assertEqual "stops at the oldest" "one" (line held)
      assertEqual "back past the newest" Text.empty (line back)
      assertEqual "position forgotten" Nothing back.recall
      assertEqual "editing leaves the walk" Nothing edited.recall
      assertEqual "nothing to recall" Text.empty (line (Composer.recalled 1 Composer.initial))
  , testCase "a cut keeps what it removed, and an empty cut keeps the last one" $ do
      let cut = Composer.cut Editor.killToStart (written "alpha" Composer.initial)
          empty = Composer.cut Editor.killToStart cut
          put = Composer.put (Editor.ofText "draft") (Composer.recalled 1 (Composer.loaded ["x"] cut))
      assertEqual "removed" Text.empty (line cut)
      assertEqual "kept" "alpha" cut.killed
      assertEqual "still kept" "alpha" empty.killed
      assertEqual "put replaces the line" "draft" (line put)
      assertEqual "and keeps the place in the history" (Just 0) put.recall
  ]
