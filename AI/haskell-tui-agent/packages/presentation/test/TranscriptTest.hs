module TranscriptTest (tests) where

import Data.Text (Text)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Transcript qualified as Transcript
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

texts :: [Transcript.Entry] -> Int -> Int -> [Text]
texts entries width limit = map Transcript.lineText (Transcript.lines entries width limit)

tests :: [TestTree]
tests =
  [ testCase "wraps at spaces" $ do
      assertEqual
        "wrapped"
        ["one two", "three"]
        (texts [Transcript.Assistant "one two three"] 8 10)
      assertEqual "long word breaks" ["abcd", "ef"] (texts [Transcript.Assistant "abcdef"] 4 10)
  , testCase "newest lines are kept" $ do
      let entries = [Transcript.Notice "new", Transcript.Notice "old"]
      assertEqual "order" ["old", "new"] (texts entries 20 10)
      assertEqual "limit" ["new"] (texts entries 20 1)
      assertEqual "count" 2 (Transcript.count entries 20)
  , testCase "control characters are removed" $ do
      assertEqual "sanitized" ["a    b", "c"] (Transcript.sanitize "a\tb\ESC\nc\r")
      assertEqual "wide" 4 (Transcript.textWidth "안녕")
      assertEqual "fit left" "녕" (Transcript.fitLeft "안녕" 3)
  , testCase "wide characters wrap by cell width" $
      assertEqual "wrapped" ["안녕", "하세", "요"] (texts [Transcript.Assistant "안녕하세요"] 5 10)
  , testCase "assistant markdown keeps its markers and gains colours" $ do
      assertEqual
        "segments"
        [
          [ ("say ", Attributes.defAttr)
          , ("**", Attributes.withForeColor Attributes.defAttr Attributes.brightBlack)
          , ("hi", Attributes.withStyle Attributes.defAttr Attributes.bold)
          , ("**", Attributes.withForeColor Attributes.defAttr Attributes.brightBlack)
          ]
        ]
        [ [(segment.text, segment.attr) | segment <- row.segments]
        | row <- Transcript.lines [Transcript.Assistant "say **hi**"] 40 10
        ]
  , testCase "styles survive wrapping" $ do
      let rows = Transcript.lines [Transcript.Assistant "aa `code span` bb"] 8 10
      assertEqual "texts" ["aa", "`code", "span` bb"] (map Transcript.lineText rows)
      assertEqual
        "code colour carries over"
        [Attributes.SetTo Attributes.green]
        [Attributes.attrForeColor segment.attr | segment <- take 1 (rows !! 2).segments]
  , testCase "other entries keep a single colour" $ do
      let rows = Transcript.lines [Transcript.Notice "**not markdown**"] 40 10
      assertEqual
        "notice"
        [[("**not markdown**", Attributes.withForeColor Attributes.defAttr Attributes.yellow)]]
        [[(segment.text, segment.attr) | segment <- row.segments] | row <- rows]
  ]
