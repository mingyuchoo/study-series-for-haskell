module ViewTest (tests) where

import Chat.Interaction qualified as Interaction
import Graphics.Vty.Image qualified as Image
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
  ]
