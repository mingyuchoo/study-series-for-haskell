module ViewTest (tests) where

import Chat.Interaction qualified as Interaction
import Data.Text qualified as Text
import Graphics.Vty.Image qualified as Image
import Graphics.Vty.Input.Events (Key (..))
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity (ToolActivity))
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.App qualified as App
import Presentation.Layout qualified as Layout
import Presentation.View qualified as View
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "fills the terminal" $ do
      let (model, _) = App.start Provider.Claude Layout.sequential (60, 20)
          (image, cursor) = View.render model
      assertEqual "height" 20 (Image.imageHeight image)
      assertEqual "width" 60 (Image.imageWidth image)
      assertEqual "cursor in input" (Just (2, 19)) cursor
  , testCase "transcript focus hides cursor and keeps terminal bounds with scrollbar" $ do
      let (started, _) = App.start Provider.Claude Layout.sequential (60, 20)
          reply = Text.intercalate "\n" (replicate 50 "line")
          (filled, _) = App.update started (App.AgentEvent (Event.Text reply))
          (focused, _) = App.update filled (App.Key (KChar '\t') [])
          (image, cursor) = View.render focused
      assertEqual "height" 20 (Image.imageHeight image)
      assertEqual "width" 60 (Image.imageWidth image)
      assertEqual "cursor hidden in transcript" Nothing cursor
  , testCase "split view with tools pane fits terminal bounds" $ do
      let (started, _) = App.start Provider.Claude Layout.sequential (100, 24)
          (opened, _) =
            App.update
              started
              ( App.AgentEvent
                  ( Event.Tool
                      ToolActivity
                        { id = "t1"
                        , name = Just "Read"
                        , status = ToolActivity.Running
                        }
                  )
              )
          (focusedTools, _) =
            App.update opened (App.Clicked (App.transcriptPaneWidth opened) 5)
          (image, cursor) = View.render focusedTools
      assertBool "tools pane visible" (App.toolsPaneVisible focusedTools)
      assertEqual "height" 24 (Image.imageHeight image)
      assertEqual "width" 100 (Image.imageWidth image)
      assertEqual "cursor hidden in tools pane" Nothing cursor
  , testCase "dialog fits" $ do
      let (started, _) = App.start Provider.Claude Layout.sequential (40, 12)
          (model, _) =
            App.update started . App.Asked $
              Interaction.CommandApproval {command = Just "rm -rf build", reason = Just "clean"}
          (image, cursor) = View.render model
      assertEqual "height" 12 (Image.imageHeight image)
      assertBool "width" (Image.imageWidth image <= 40)
      assertEqual "cursor hidden on permission dialog" Nothing cursor
  ]
