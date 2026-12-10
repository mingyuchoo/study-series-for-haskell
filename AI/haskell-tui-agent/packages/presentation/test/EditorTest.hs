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
  , testCase "emacs word motion, transpose, and kill-ring cuts" $ do
      let base = Editor.ofText "one two three"
          backOne = Editor.wordLeft base
          backTwo = Editor.wordLeft backOne
          forwardOne = Editor.wordRight backTwo
          (killed, afterKill) = Editor.cutWordForward backTwo
          yanked = Editor.insertText (Editor.end afterKill) (" " <> killed)
          swappedEnd = Editor.transpose (Editor.ofText "ab")
          swappedMid = Editor.transpose (Editor.left (Editor.left (Editor.ofText "abc")))
      assertEqual "wordLeft 1" "one two " (Editor.beforeCursor backOne)
      assertEqual "wordLeft 2" "one " (Editor.beforeCursor backTwo)
      assertEqual "wordRight" "one two" (Editor.beforeCursor forwardOne)
      assertEqual "cutWordForward killed" "two" killed
      assertEqual "cutWordForward remaining" "one  three" (Editor.contents afterKill)
      assertEqual "yanked" "one  three two" (Editor.contents yanked)
      assertEqual "transpose at end" "ba" (Editor.contents swappedEnd)
      assertEqual "transpose in middle" "bac" (Editor.contents swappedMid)
      assertEqual "transpose cursor" "ba" (Editor.beforeCursor swappedMid)
  ]
