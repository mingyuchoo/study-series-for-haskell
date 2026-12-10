module TranscriptTest (tests) where

import Chat.ReplyFormat qualified as ReplyFormat
import Data.Bits ((.|.))
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Attributes qualified as Attributes
import Kernel.Provider qualified as Provider
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript qualified as Transcript
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

texts :: [Transcript.Entry] -> Int -> Int -> [Text]
texts entries width limit = map Transcript.lineText (Transcript.lines entries width limit)

rawTexts :: [Transcript.Entry] -> Int -> Int -> [Text]
rawTexts entries width limit =
  map Transcript.lineText (Transcript.linesWith Syntax.Raw entries width limit)

tests :: [TestTree]
tests =
  [ testCase "wraps at spaces" $ do
      assertEqual
        "wrapped"
        ["one two", "three"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "one two three"] 8 10)
      assertEqual
        "long word breaks"
        ["abcd", "ef"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "abcdef"] 4 10)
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
      assertEqual
        "wrapped"
        ["안녕", "하세", "요"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "안녕하세요"] 5 10)
  , testCase "assistant markdown renders without raw markers by default" $ do
      assertEqual
        "rendered segments"
        [
          [ ("say ", Attributes.defAttr)
          , ("hi", Attributes.withStyle Attributes.defAttr Attributes.bold)
          ]
        ]
        [ [(segment.text, segment.attr) | segment <- row.segments]
        | row <-
            Transcript.lines [Transcript.Assistant Nothing ReplyFormat.Markdown "say **hi**"] 40 10
        ]
      assertEqual
        "combined bold italic"
        [
          [
            ( "both"
            , Attributes.withStyle Attributes.defAttr (Attributes.bold .|. Attributes.italic)
            )
          ]
        ]
        [ [(segment.text, segment.attr) | segment <- row.segments]
        | row <-
            Transcript.lines [Transcript.Assistant Nothing ReplyFormat.Markdown "***both***"] 40 10
        ]
  , testCase "raw mode keeps markdown markers and colours" $ do
      assertEqual
        "raw segments"
        [
          [ ("say ", Attributes.defAttr)
          , ("**", Attributes.withForeColor Attributes.defAttr Attributes.brightBlack)
          , ("hi", Attributes.withStyle Attributes.defAttr Attributes.bold)
          , ("**", Attributes.withForeColor Attributes.defAttr Attributes.brightBlack)
          ]
        ]
        [ [(segment.text, segment.attr) | segment <- row.segments]
        | row <-
            Transcript.linesWith
              Syntax.Raw
              [Transcript.Assistant Nothing ReplyFormat.Markdown "say **hi**"]
              40
              10
        ]
  , testCase "assistant org replies render using org rules" $ do
      let rendered format =
            [ [(segment.text, segment.attr) | segment <- row.segments]
            | row <- Transcript.lines [Transcript.Assistant Nothing format "* say *hi*"] 40 10
            ]
          heading1 =
            Attributes.withStyle
              (Attributes.withForeColor Attributes.defAttr Attributes.brightBlue)
              (Attributes.bold .|. Attributes.underline)
      assertEqual "org heading rendered" [[("say hi", heading1)]] (rendered ReplyFormat.Org)
      assertEqual
        "markdown bullet rendered"
        ["• say hi"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "* say *hi*"] 40 10)
      assertEqual
        "org heading raw"
        ["* say *hi*"]
        (rawTexts [Transcript.Assistant Nothing ReplyFormat.Org "* say *hi*"] 40 10)
  , testCase "styles survive wrapping" $ do
      let rows =
            Transcript.lines
              [Transcript.Assistant Nothing ReplyFormat.Markdown "aa `code span` bb"]
              8
              10
      assertEqual "texts" ["aa code", "span bb"] (map Transcript.lineText rows)
      assertEqual
        "code colour carries over"
        [Attributes.SetTo Attributes.green]
        [ Attributes.attrForeColor segment.attr
        | segment <- take 1 (rows !! 1).segments
        ]
  , testCase "rendered lists and quotes keep hanging indents" $ do
      assertEqual
        "bullet hanging indent"
        ["• one two", "  three"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "- one two three"] 10 10)
      assertEqual
        "quote hanging indent"
        ["│ one two", "│ three"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "> one two three"] 10 10)
  , testCase "rendered rules and fenced code blocks fit width" $ do
      assertEqual
        "rule"
        [Text.replicate 10 "─"]
        (texts [Transcript.Assistant Nothing ReplyFormat.Markdown "---"] 10 10)
      assertEqual
        "code block"
        ["┌─ hs ──────────", "│ main = putStr", "└───────────────"]
        ( texts
            [Transcript.Assistant Nothing ReplyFormat.Markdown "```hs\nmain = putStr\n```"]
            16
            10
        )
  , testCase "rendered markdown table aligns wide characters and columns" $ do
      let tableMd =
            Text.intercalate
              "\n"
              [ "| 이름 | 값 |"
              , "| --- | ---: |"
              , "| 철수 | 10 |"
              , "| 영희 | 200 |"
              ]
          rendered = texts [Transcript.Assistant Nothing ReplyFormat.Markdown tableMd] 40 20
      assertEqual
        "table rows"
        [ "┌──────┬─────┐"
        , "│ 이름 │  값 │"
        , "├──────┼─────┤"
        , "│ 철수 │  10 │"
        , "│ 영희 │ 200 │"
        , "└──────┴─────┘"
        ]
        rendered
      assertBool
        "all rows have equal display width"
        (all (\row -> Transcript.textWidth row == 14) rendered)
  , testCase "rendered markdown table wraps wide columns to fit terminal width" $ do
      let tableMd =
            Text.intercalate
              "\n"
              [ "| ID | Description |"
              , "| --- | --- |"
              , "| 1 | alpha beta gamma delta |"
              ]
          rendered = texts [Transcript.Assistant Nothing ReplyFormat.Markdown tableMd] 20 20
      assertBool
        "fits within 20 columns"
        (all (\row -> Transcript.textWidth row <= 20) rendered)
      assertBool "wrapped onto multiple rows" (length rendered > 5)
  , testCase "rendered org table draws borders and promotes header" $ do
      let tableOrg =
            Text.intercalate
              "\n"
              [ "| Key | Val |"
              , "|-----+-----|"
              , "| a   | 1   |"
              ]
      assertEqual
        "org table rows"
        [ "┌─────┬─────┐"
        , "│ Key │ Val │"
        , "├─────┼─────┤"
        , "│ a   │ 1   │"
        , "└─────┴─────┘"
        ]
        (texts [Transcript.Assistant Nothing ReplyFormat.Org tableOrg] 40 20)
  , testCase "user questions have a left accent bar and role headers separate turns" $ do
      assertEqual
        "user with wrapped accent bar"
        [ ""
        , "── You ─────────"
        , "┃ hello world"
        , "┃ again"
        ]
        (texts [Transcript.User "hello world again"] 16 10)
      assertEqual
        "assistant header without left bar on body"
        [ ""
        , "── Claude ──────"
        , "plain answer"
        ]
        ( texts
            [Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "plain answer"]
            16
            10
        )
  , testCase "rendered links preserve url lookup by line and column" $ do
      let rows =
            Transcript.lines
              [ Transcript.Assistant
                  Nothing
                  ReplyFormat.Markdown
                  "- [[2026] Docs](https://example.com/a_(b))"
              ]
              50
              10
      case rows of
        [row] -> do
          assertEqual "clean link text" "• [2026] Docs ↗" (Transcript.lineText row)
          assertEqual
            "first url"
            (Just "https://example.com/a_(b)")
            (Transcript.lineFirstUrl row)
          assertEqual "bullet column has no url" Nothing (Transcript.urlAtColumn 0 row)
          assertEqual
            "label column has url"
            (Just "https://example.com/a_(b)")
            (Transcript.urlAtColumn 4 row)
        _ -> assertFailure "expected one rendered row"
  , testCase "other entries keep a single colour" $ do
      let rows = Transcript.lines [Transcript.Notice "**not markdown**"] 40 10
      assertEqual
        "notice"
        [[("**not markdown**", Attributes.withForeColor Attributes.defAttr Attributes.yellow)]]
        [[(segment.text, segment.attr) | segment <- row.segments] | row <- rows]
  ]
