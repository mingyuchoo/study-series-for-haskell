module EditorTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Editor (Editor)
import Presentation.Editor qualified as Editor
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

typeText :: Editor -> Text -> Editor
typeText = Text.foldl' Editor.insert

tests :: [TestTree]
tests =
  [ testCase "editing" $ do
      let inserted = Editor.insert (Editor.left (typeText Editor.empty "helo")) 'l'
          deleted = Editor.delete inserted
          atStart = Editor.backspace (Editor.home deleted)
      assertEqual "insert in middle" "hello" (Editor.contents inserted)
      assertEqual "before cursor" "hell" (Editor.beforeCursor inserted)
      assertEqual "delete" "hell" (Editor.contents deleted)
      assertEqual "backspace at start" "hell" (Editor.contents atStart)
      assertEqual "kill to end" "" (Editor.contents (Editor.killToEnd atStart))
  , testCase "words and unicode" $ do
      assertEqual
        "kill word"
        "안녕 "
        (Editor.contents (Editor.killWord (Editor.ofText "안녕 world  ")))
      assertEqual
        "unicode backspace"
        "안"
        (Editor.contents (Editor.backspace (Editor.ofText "안녕")))
      assertBool "empty" (Editor.isEmpty Editor.empty)
  ]
