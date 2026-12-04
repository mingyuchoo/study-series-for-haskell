module PaneTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Ansi qualified as Ansi
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Presentation.Transcript (Segment (..))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

filled :: [Text] -> Pane
filled = foldl (flip Pane.append) (Pane.start "make" Nothing)

numbered :: Int -> [Text]
numbered count = [Text.pack ("line " <> show number) | number <- [1 .. count]]

shownRows :: Int -> Int -> Pane -> [Text]
shownRows width height pane = map Ansi.text (Pane.window width height pane)

statusOf :: Pane -> Maybe Pane.Status
statusOf pane = (.status) <$> Pane.current pane

tests :: [TestTree]
tests =
  [ testCase "terminal control sequences are taken out of a line" $ do
      assertEqual "colour" "error: bad" (Pane.clean "\ESC[1;31merror\ESC[0m: bad")
      assertEqual "title" "ready" (Pane.clean "\ESC]0;window\BELready")
      assertEqual "title ended by an escape" "ready" (Pane.clean "\ESC]0;window\ESC\\ready")
      assertEqual "carriage return" "done" (Pane.clean "10%\r50%\rdone\r")
      assertEqual "plain" "plain text" (Pane.clean "plain text")
      assertEqual "cut off" "half" (Pane.clean "half\ESC[3")
  , testCase "a run is shown under a heading with its newest lines last" $ do
      let pane = filled (numbered 10)
      assertEqual "bottom" ["line 8", "line 9", "line 10"] (shownRows 20 3 pane)
      assertEqual
        "whole"
        ["! make · running", "line 1"]
        (shownRows 30 5 (filled ["line 1"]))
      assertEqual "empty" ["! make · running"] (shownRows 30 3 (Pane.start "make" Nothing))
  , testCase "long lines wrap and the end stays in view" $ do
      let pane = filled ["aaaa bbbb cccc"]
      assertEqual "wrapped" ["bbbb", "cccc"] (shownRows 5 2 pane)
  , testCase "scrolling moves back through the output and stops at its ends" $ do
      let pane = filled (numbered 10)
          back = Pane.scroll 4 pane
      assertEqual "earlier" ["line 4", "line 5", "line 6"] (shownRows 20 3 back)
      assertEqual "top" 11 (Pane.scroll 50 pane).offset
      assertEqual "bottom" 0 (Pane.scroll (-50) back).offset
  , testCase "new output does not move a view that was scrolled back" $ do
      let back = Pane.scroll 4 (filled (numbered 10))
          more = Pane.append "line 11" back
          following = Pane.append "line 11" (filled (numbered 10))
      assertEqual "held" (Pane.window 20 3 back) (Pane.window 20 3 more)
      assertEqual
        "follows"
        ["line 9", "line 10", "line 11"]
        (shownRows 20 3 following)
  , testCase "only the most recent output and runs are kept" $ do
      let pane = filled (numbered (Pane.maxRows + 5))
          rows = maybe [] Pane.printed (Pane.current pane)
          many =
            foldl
              (\earlier number -> Pane.start (Text.pack (show number)) (Just earlier))
              pane
              [1 .. Pane.maxRuns + 3]
      assertEqual "kept" Pane.maxRows (length rows)
      assertEqual "oldest" (Just "line 6") (lookup Pane.maxRows (zip [1 ..] rows))
      assertEqual "runs" Pane.maxRuns (length many.runs)
  , testCase "runs follow one another, each under its own heading" $ do
      let first = Pane.finish (Pane.Exited 0) (filled ["built"])
          second = Pane.append "ok" (Pane.begin (Pane.Agent "t1") "cabal   test\n  all" (Just first))
      assertEqual
        "listing"
        ["! make · exit 0", "built", "", "● cabal test all · running", "ok"]
        (shownRows 40 10 second)
      assertEqual "title" " Terminal · 2 commands" (Pane.title second)
      assertEqual "one" " Terminal · 1 command" (Pane.title first)
      assertBool "scrolled" ("3 lines up" `Text.isInfixOf` Pane.title (Pane.scroll 3 second))
  , testCase "a heading says how its run stands" $ do
      let heading status = Pane.heading <$> Pane.current (Pane.finish status (filled []))
      assertEqual "exited" (Just "! make · exit 2") (heading (Pane.Exited 2))
      assertEqual "stopped" (Just "! make · cancelled") (heading (Pane.Stopped "cancelled"))
      assertEqual "done" (Just "! make · done") (heading Pane.Done)
      assertEqual "failed" (Just "! make · failed") (heading Pane.Failed)
  , testCase "an agent's run is completed by its key, whatever ran since" $ do
      let first = Pane.begin (Pane.Agent "a") "ls" Nothing
          second = Pane.begin (Pane.Agent "b") "pwd" (Just first)
          ended = Pane.record "a" Pane.Done (Just ["x\ESC[0m", "y"]) second
          unknown = Pane.record "zz" Pane.Failed (Just ["lost"]) second
      assertEqual
        "listing"
        ["● ls · done", "x", "y", "", "● pwd · running"]
        (shownRows 40 10 ended)
      assertEqual "unknown key" second unknown
  , testCase "a pane opened by the agent stays hidden and one opened by the user is shown" $ do
      let agent = Pane.begin (Pane.Agent "a") "ls" Nothing
          user = Pane.start "make" (Just agent)
          later = Pane.begin (Pane.Agent "b") "pwd" (Just (Pane.toggle user))
      assertEqual "agent" Pane.Hidden agent.visibility
      assertEqual "user" Pane.Shown user.visibility
      assertEqual "kept hidden" Pane.Hidden later.visibility
      assertEqual
        "kept shown"
        Pane.Shown
        (Pane.begin (Pane.Agent "b") "pwd" (Just user)).visibility
  , testCase "only a failed command of the user is reported to the agent" $ do
      let pane = filled (["----", "src/Main.hs:3: error"] <> numbered 30)
          reportOf status = Pane.current (Pane.finish status pane) >>= Pane.report
          reported = maybe [] Text.lines (reportOf (Pane.Exited 2))
          agent = Pane.record "a" Pane.Failed (Just ["bad"]) (Pane.begin (Pane.Agent "a") "make" Nothing)
      assertEqual "running" Nothing (reportOf Pane.Running)
      assertEqual "passed" Nothing (reportOf (Pane.Exited 0))
      assertEqual "stopped" Nothing (reportOf (Pane.Stopped "cancelled"))
      assertEqual "agent" Nothing (Pane.current agent >>= Pane.report)
      assertEqual "agent status" (Just Pane.Failed) (statusOf agent)
      assertBool "command" (any ("`make`" `Text.isInfixOf`) (take 1 reported))
      assertBool "status" (any ("exit status 2" `Text.isInfixOf`) (take 1 reported))
      assertEqual "tail" (drop 10 (numbered 30)) (drop 1 reported)
  , testCase "lines without words are left out of the report" $ do
      let pane = Pane.finish (Pane.Exited 1) (filled ["----", "bad thing", "", "^^^^"])
      assertEqual
        "worded"
        (Just ["bad thing"])
        (drop 1 . Text.lines <$> (Pane.current pane >>= Pane.report))
  , testCase "the pane goes beside the transcript only on a wide screen" $ do
      let pane = Just (Pane.start "make" Nothing)
      assertEqual "none" Pane.Whole (Pane.split (200, 50) Nothing)
      assertEqual "wide" (Pane.Side 48) (Pane.split (120, 40) pane)
      assertEqual "edge" (Pane.Side 40) (Pane.split (Pane.minSideColumns, 40) pane)
      assertEqual "narrow" (Pane.Below 7) (Pane.split (80, 24) pane)
      assertEqual "tiny" (Pane.Below 3) (Pane.split (80, 6) pane)
      assertEqual "hidden" Pane.Whole (Pane.split (120, 40) (Pane.toggle <$> pane))
  , testCase "output that arrives in pieces is put together line by line" $ do
      let started = Pane.begin (Pane.Agent "a") "make" Nothing
          fed = foldl (flip (Pane.feed "a")) started ["one\ntw", "o\nthr", "ee"]
          other = Pane.feed "b" "lost" fed
          kept = Pane.record "a" (Pane.Exited 0) Nothing fed
          replaced = Pane.record "a" (Pane.Exited 1) (Just ["whole"]) fed
      assertEqual
        "while running"
        ["● make · running", "one", "two", "thr"]
        (shownRows 40 9 (Pane.feed "a" "\nthr" (Pane.feed "a" "one\ntwo" started)))
      assertEqual
        "unfinished line"
        ["● make · running", "one", "two", "three"]
        (shownRows 40 9 fed)
      assertEqual "another key" fed other
      assertEqual "kept" ["● make · exit 0", "one", "two", "three"] (shownRows 40 9 kept)
      assertEqual "no leftover" (Just "") ((.partial) <$> Pane.current kept)
      assertEqual
        "replaced by the whole"
        ["● make · exit 1", "whole"]
        (shownRows 40 9 replaced)
  , testCase "a view scrolled back stays put while an agent's output grows" $ do
      let pane =
            Pane.scroll 2 (Pane.feed "a" "1\n2\n3\n4\n" (Pane.begin (Pane.Agent "a") "make" Nothing))
          more = Pane.feed "a" "5\n6\n" pane
      assertEqual "held" (Pane.window 20 2 pane) (Pane.window 20 2 more)
  , testCase "colour a program printed is kept, across lines, and its text stays plain" $ do
      let pane = filled ["\ESC[31mred", "still red\ESC[0m plain"]
          rows = maybe [] (.rows) (Pane.current pane)
          red = Attributes.withForeColor Attributes.defAttr (Attributes.ISOColor 1)
      assertEqual "text" (Just ["still red plain", "red"]) (Pane.printed <$> Pane.current pane)
      assertEqual
        "first"
        [[(red, "red")]]
        [[(segment.attr, segment.text) | segment <- row] | row <- drop 1 rows]
      assertEqual
        "second"
        [[(red, "still red"), (Attributes.defAttr, " plain")]]
        [[(segment.attr, segment.text) | segment <- row] | row <- take 1 rows]
  , testCase "output without colour gets a little of its own" $ do
      let attrs pane = [map (.attr) row | row <- reverse (maybe [] (.rows) (Pane.current pane))]
          tone = Attributes.withForeColor Attributes.defAttr
          bold attr = attr `Attributes.withStyle` Attributes.bold
      assertEqual
        "severity and place"
        [ [bold (tone Attributes.red), tone Attributes.red]
        , [tone Attributes.yellow]
        , [Attributes.defAttr]
        ]
        (attrs (filled ["src/A.hs:3:1: error: bad", "warning: unused", "0 errors found"]))
      assertEqual
        "a diff only after its first hunk"
        [ [Attributes.defAttr]
        , [tone Attributes.cyan]
        , [tone Attributes.green]
        , [tone Attributes.red]
        ]
        (attrs (filled ["- a list item", "@@ -1 +1 @@", "+new", "-old"]))
      assertEqual
        "a coloured line is left as it came"
        [[tone (Attributes.ISOColor 2)]]
        (attrs (filled ["\ESC[32merror: not really\ESC[0m"]))
  , testCase "the heading colours the command line and how it ended" $ do
      let run status =
            Pane.current
              (Pane.finish status (Pane.start "FOO=1 make -j4 'all tests' | tee $LOG" Nothing))
          parts status =
            maybe [] (map (\segment -> (segment.text, segment.attr)) . Pane.headingLine) (run status)
          tone = Attributes.withForeColor Attributes.defAttr
          attrOf status text = lookup text (parts status)
          bold = Attributes.defAttr `Attributes.withStyle` Attributes.bold
      assertEqual "assignment" (Just (tone Attributes.cyan)) (attrOf Pane.Running "FOO=1")
      assertEqual "program" (Just bold) (attrOf Pane.Running "make")
      assertEqual "option" (Just (tone Attributes.yellow)) (attrOf Pane.Running "-j4")
      assertEqual "string" (Just (tone Attributes.green)) (attrOf Pane.Running "'all tests'")
      assertEqual "operator" (Just (tone Attributes.brightMagenta)) (attrOf Pane.Running "|")
      assertEqual "program after a pipe" (Just bold) (attrOf Pane.Running "tee")
      assertEqual "variable" (Just (tone Attributes.cyan)) (attrOf Pane.Running "$LOG")
      assertEqual "running" (Just (tone Attributes.yellow)) (attrOf Pane.Running "running")
      assertEqual "passed" (Just (tone Attributes.green)) (attrOf (Pane.Exited 0) "exit 0")
      assertEqual "failed" (Just (tone Attributes.red)) (attrOf (Pane.Exited 2) "exit 2")
  ]
