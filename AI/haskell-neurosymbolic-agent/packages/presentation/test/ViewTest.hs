module ViewTest (tests) where

import Chat.Interaction qualified as Interaction
import Data.Text qualified as Text
import Graphics.Vty.Image qualified as Image
import Graphics.Vty.Input.Events (Key (..), Modifier (MCtrl))
import Kernel.Provider qualified as Provider
import Presentation.App qualified as App
import Presentation.Layout qualified as Layout
import Presentation.View qualified as View
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "fills the terminal" $ do
      let (model, _) = App.start Provider.Claude "/work" Layout.sequential (60, 20)
          (image, (column, row)) = View.render model
      assertEqual "height" 20 (Image.imageHeight image)
      assertEqual "width" 60 (Image.imageWidth image)
      assertEqual "cursor row" 19 row
      assertEqual "cursor after prompt" 2 column
  , testCase "dialog fits" $ do
      let (started, _) = App.start Provider.Claude "/work" Layout.sequential (40, 12)
          (model, _) =
            App.update started . App.Asked $
              Interaction.CommandApproval {command = Just "rm -rf build", reason = Just "clean"}
          (image, _) = View.render model
      assertEqual "height" 12 (Image.imageHeight image)
      assertBool "width" (Image.imageWidth image <= 40)
  , testCase "the status line says how to scroll and when the view is scrolled back" $ do
      let (started, _) = App.start Provider.Claude "/work" Layout.sequential (120, 12)
          idle = fst (App.update started App.Finished)
          feed = foldl (\current message -> fst (App.update current message))
          typed text = [App.Key (KChar character) [] | character <- text]
          helped = feed idle (typed "/help" <> [App.Key KEnter []])
          up = feed helped [App.Key KPageUp []]
          paned =
            feed
              helped
              (typed "!ls" <> [App.Key KEnter [], App.ShellFinished (Right 0), App.Finished])
          working = feed up (typed "hello" <> [App.Key KEnter [], App.Key KPageUp []])
          other = [App.Key (KChar 'x') [MCtrl], App.Key (KChar 'o') []]
          prefixed = feed idle [App.Key (KChar 'x') [MCtrl]]
          escaped = feed idle [App.Key KEsc []]
          reading = feed paned other
          onPane = feed reading other
      assertBool "keys" ("C-v/M-v: scroll" `Text.isInfixOf` View.statusText idle)
      assertBool "other window" ("C-x o: other window" `Text.isInfixOf` View.statusText idle)
      assertBool "prefix" ("C-x-" `Text.isInfixOf` View.statusText prefixed)
      assertBool "escape" ("ESC-" `Text.isInfixOf` View.statusText escaped)
      assertBool "conversation" ("[Conversation]" `Text.isInfixOf` View.statusText reading)
      assertBool "pane" ("[Pane]" `Text.isInfixOf` View.statusText onPane)
      assertBool "scrolled" ("lines up" `Text.isInfixOf` View.statusText up)
      assertBool "how to return" ("End: newest" `Text.isInfixOf` View.statusText up)
      assertBool "scrolled while working" ("lines up" `Text.isInfixOf` View.statusText working)
      assertBool
        "pane title"
        (maybe False (("C-x o: focus" `Text.isInfixOf`) . View.paneTitle) paned.pane)
  ]
