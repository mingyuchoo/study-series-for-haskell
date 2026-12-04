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
  , testCase "word motion, word kills, transpose and yank" $ do
      let line = Editor.ofText "one two-three"
          back = Editor.wordLeft line
          start = Editor.home line
      assertEqual "word left" "one two-" (Editor.beforeCursor back)
      assertEqual "word right" "one" (Editor.beforeCursor (Editor.wordRight start))
      assertEqual "kill word left" "one two-" (Editor.contents (Editor.killWordLeft line))
      assertEqual "kill word right" " two-three" (Editor.contents (Editor.killWordRight start))
      assertEqual "removed" "three" (Editor.removed line (Editor.killWordLeft line))
      assertEqual "removed ahead" "one" (Editor.removed start (Editor.killWordRight start))
      assertEqual
        "transpose at the end"
        "one two-threee"
        (Editor.contents (Editor.transpose (Editor.ofText "one two-threee")))
      assertEqual
        "transpose inside"
        "ba"
        (Editor.contents (Editor.transpose (Editor.left (Editor.ofText "ab"))))
      assertEqual "yank" "one two-three!!" (Editor.contents (Editor.yank "!!" line))
  ]
