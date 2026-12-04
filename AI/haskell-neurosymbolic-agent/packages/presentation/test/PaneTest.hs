module PaneTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

filled :: [Text] -> Pane
filled = foldl (flip Pane.append) (Pane.start "make")

numbered :: Int -> [Text]
numbered count = [Text.pack ("line " <> show number) | number <- [1 .. count]]

tests :: [TestTree]
tests =
  [ testCase "terminal control sequences are taken out of a line" $ do
      assertEqual "colour" "error: bad" (Pane.clean "\ESC[1;31merror\ESC[0m: bad")
      assertEqual "title" "ready" (Pane.clean "\ESC]0;window\BELready")
      assertEqual "title ended by an escape" "ready" (Pane.clean "\ESC]0;window\ESC\\ready")
      assertEqual "carriage return" "done" (Pane.clean "10%\r50%\rdone\r")
      assertEqual "plain" "plain text" (Pane.clean "plain text")
      assertEqual "cut off" "half" (Pane.clean "half\ESC[3")
  , testCase "the newest lines are the ones shown" $ do
      let pane = filled (numbered 10)
      assertEqual "bottom" ["line 8", "line 9", "line 10"] (Pane.window 20 3 pane)
      assertEqual "short" ["line 1"] (Pane.window 20 3 (filled ["line 1"]))
      assertEqual "empty" [] (Pane.window 20 3 (Pane.start "make"))
  , testCase "long lines wrap and the end stays in view" $ do
      let pane = filled ["aaaa bbbb cccc"]
      assertEqual "wrapped" ["bbbb", "cccc"] (Pane.window 5 2 pane)
  , testCase "scrolling moves back through the output and stops at its ends" $ do
      let pane = filled (numbered 10)
          back = Pane.scroll 4 pane
      assertEqual "earlier" ["line 4", "line 5", "line 6"] (Pane.window 20 3 back)
      assertEqual "top" 10 (Pane.scroll 50 pane).offset
      assertEqual "bottom" 0 (Pane.scroll (-50) back).offset
  , testCase "new output does not move a view that was scrolled back" $ do
      let back = Pane.scroll 4 (filled (numbered 10))
          more = Pane.append "line 11" back
          following = Pane.append "line 11" (filled (numbered 10))
      assertEqual "held" (Pane.window 20 3 back) (Pane.window 20 3 more)
      assertEqual "follows" ["line 9", "line 10", "line 11"] (Pane.window 20 3 following)
  , testCase "only the most recent output is kept" $ do
      let pane = filled (numbered (Pane.maxRows + 5))
      assertEqual "kept" Pane.maxRows (length pane.rows)
      assertEqual "oldest" (Just "line 6") (lookup Pane.maxRows (zip [1 ..] pane.rows))
  , testCase "the title names the command and how it stands" $ do
      let pane = filled (numbered 10)
      assertEqual "running" " ! make · running" (Pane.title pane)
      assertEqual "exited" " ! make · exit 2" (Pane.title (Pane.finish (Pane.Exited 2) pane))
      assertEqual
        "stopped"
        " ! make · cancelled"
        (Pane.title (Pane.finish (Pane.Stopped "cancelled") pane))
      assertBool "scrolled" ("3 lines up" `Text.isInfixOf` Pane.title (Pane.scroll 3 pane))
  , testCase "only a failed command is reported to the agent" $ do
      let pane = filled (["----", "src/Main.hs:3: error"] <> numbered 30)
          failed = Pane.report (Pane.finish (Pane.Exited 2) pane)
          reported = maybe [] Text.lines failed
      assertEqual "running" Nothing (Pane.report pane)
      assertEqual "passed" Nothing (Pane.report (Pane.finish (Pane.Exited 0) pane))
      assertEqual "stopped" Nothing (Pane.report (Pane.finish (Pane.Stopped "cancelled") pane))
      assertBool "command" (any ("`make`" `Text.isInfixOf`) (take 1 reported))
      assertBool "status" (any ("exit status 2" `Text.isInfixOf`) (take 1 reported))
      assertEqual "tail" (drop 10 (numbered 30)) (drop 1 reported)
  , testCase "lines without words are left out of the report" $ do
      let pane = Pane.finish (Pane.Exited 1) (filled ["----", "bad thing", "", "^^^^"])
      assertEqual "worded" (Just ["bad thing"]) (drop 1 . Text.lines <$> Pane.report pane)
  , testCase "the pane goes beside the transcript only on a wide screen" $ do
      let pane = Just (Pane.start "make")
      assertEqual "none" Pane.Whole (Pane.split (200, 50) Nothing)
      assertEqual "wide" (Pane.Side 48) (Pane.split (120, 40) pane)
      assertEqual "edge" (Pane.Side 40) (Pane.split (Pane.minSideColumns, 40) pane)
      assertEqual "narrow" (Pane.Below 7) (Pane.split (80, 24) pane)
      assertEqual "tiny" (Pane.Below 3) (Pane.split (80, 6) pane)
      assertEqual "hidden" Pane.Whole (Pane.split (120, 40) (Pane.toggle <$> pane))
  ]
