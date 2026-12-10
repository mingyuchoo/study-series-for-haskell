module LayoutTest (tests) where

import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Maybe (fromJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider qualified as Provider
import Presentation.Layout (Layout)
import Presentation.Layout qualified as Layout
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript qualified as Transcript
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)
import Test.Tasty.QuickCheck
  ( Gen
  , chooseInt
  , elements
  , forAll
  , testProperty
  , vectorOf
  , withNumTests
  , (.&&.)
  , (===)
  )

alphabet :: [Text]
alphabet =
  [ "a"
  , "bc"
  , " "
  , "  "
  , "세"
  , "界"
  , "\n"
  , "\t"
  , "word"
  , "é"
  , "**"
  , "*"
  , "_"
  , "~~"
  , "`"
  , "```"
  , "# "
  , "- "
  , "- [x] "
  , "> "
  , "[a](b)"
  , "https://x.y"
  , "|"
  , " | "
  , "| --- | --- |"
  , "|---+---|"
  , "#+begin_src"
  , "#+end_src"
  , "#+begin_quote"
  , "#+end_quote"
  ]

chunks :: Gen [Text]
chunks = do
  count <- chooseInt (1, 40)
  vectorOf count $ do
    pieces <- chooseInt (1, 4)
    Text.concat <$> vectorOf pieces (elements alphabet)

everything :: Layout -> [Transcript.Line]
everything layout = Layout.window layout (Layout.total layout + 1) 0

streamed :: Syntax.Mode -> ReplyFormat -> Int -> [Text] -> Layout
streamed mode format width = \case
  [] -> Layout.emptyWith mode width
  first : rest ->
    foldl
      (\layout chunk -> fromJust (Layout.extendAssistant layout chunk))
      ( Layout.push
          (Layout.emptyWith mode width)
          (Transcript.Assistant (Just Provider.Claude) format first)
      )
      rest

longChunks :: Gen [Text]
longChunks = do
  count <- chooseInt (1, 30)
  vectorOf count $ do
    repeats <- chooseInt (1, 400)
    piece <- elements alphabet
    pure (Text.replicate repeats piece)

notices :: Int -> [Transcript.Entry]
notices count = [Transcript.Notice (Text.pack (show index)) | index <- [0 .. count - 1]]

checkIncremental :: Syntax.Mode -> ReplyFormat -> Int -> [Text] -> Bool
checkIncremental mode format width pieces =
  let incremental = streamed mode format width pieces
      full =
        Layout.ofEntriesWith
          Layout.sequential
          mode
          width
          [Transcript.Assistant (Just Provider.Claude) format (Text.concat pieces)]
   in everything incremental == everything full
        && Layout.total incremental == Layout.total full

tests :: [TestTree]
tests =
  [ testProperty "incremental wrapping matches full wrapping (markdown rendered)" $
      withNumTests 2000 $
        forAll ((,) <$> chooseInt (1, 24) <*> chunks) $ \(width, pieces) ->
          let incremental = streamed Syntax.Rendered ReplyFormat.Markdown width pieces
              full =
                Layout.ofEntriesWith
                  Layout.sequential
                  Syntax.Rendered
                  width
                  [Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown (Text.concat pieces)]
           in everything incremental === everything full
                .&&. Layout.total incremental === Layout.total full
  , testProperty "incremental wrapping matches full wrapping (org rendered)" $
      withNumTests 2000 $
        forAll ((,) <$> chooseInt (1, 24) <*> chunks) $ \(width, pieces) ->
          let incremental = streamed Syntax.Rendered ReplyFormat.Org width pieces
              full =
                Layout.ofEntriesWith
                  Layout.sequential
                  Syntax.Rendered
                  width
                  [Transcript.Assistant (Just Provider.Claude) ReplyFormat.Org (Text.concat pieces)]
           in everything incremental === everything full
                .&&. Layout.total incremental === Layout.total full
  , testProperty "incremental wrapping matches full wrapping (raw)"
      $ withNumTests 500
      $ forAll
        ( (,,)
            <$> elements [ReplyFormat.Markdown, ReplyFormat.Org]
            <*> chooseInt (1, 24)
            <*> chunks
        )
      $ \(format, width, pieces) ->
        checkIncremental Syntax.Raw format width pieces
  , testProperty "incremental wrapping matches full wrapping for long lines"
      $ withNumTests 200
      $ forAll
        ( (,,,)
            <$> elements [Syntax.Rendered, Syntax.Raw]
            <*> elements [ReplyFormat.Markdown, ReplyFormat.Org]
            <*> chooseInt (1, 40)
            <*> longChunks
        )
      $ \(mode, format, width, pieces) ->
        let incremental = streamed mode format width pieces
            full =
              Layout.ofEntriesWith
                Layout.sequential
                mode
                width
                [Transcript.Assistant (Just Provider.Claude) format (Text.concat pieces)]
         in everything incremental === everything full
              .&&. Layout.total incremental === Layout.total full
  , testCase "streaming a markdown table incrementally matches full layout" $ do
      let tableChunks =
            [ "| Name | "
            , "Val |\n| --"
            , "- | ---: |\n"
            , "| Alice | 10 |\n"
            , "| Bob | 20000 |\n"
            , "\nAfter"
            ]
          incremental = streamed Syntax.Rendered ReplyFormat.Markdown 30 tableChunks
          full =
            Layout.ofEntriesWith
              Layout.sequential
              Syntax.Rendered
              30
              [ Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown (Text.concat tableChunks)
              ]
      assertEqual "lines" (everything full) (everything incremental)
      assertEqual "total" (Layout.total full) (Layout.total incremental)
  , testCase "streaming an org table incrementally matches full layout" $ do
      let tableChunks =
            [ "| A | B |\n"
            , "|---+---|\n"
            , "| 1 | 2000 |\n"
            , "done"
            ]
          incremental = streamed Syntax.Rendered ReplyFormat.Org 30 tableChunks
          full =
            Layout.ofEntriesWith
              Layout.sequential
              Syntax.Rendered
              30
              [Transcript.Assistant (Just Provider.Claude) ReplyFormat.Org (Text.concat tableChunks)]
      assertEqual "lines" (everything full) (everything incremental)
      assertEqual "total" (Layout.total full) (Layout.total incremental)
  , testCase "setMode switches between rendered and raw" $ do
      let entries =
            [ Transcript.Assistant (Just Provider.Claude) ReplyFormat.Markdown "**bold**"
            , Transcript.Assistant (Just Provider.Codex) ReplyFormat.Org "* Title"
            ]
          rendered = Layout.ofEntriesWith Layout.sequential Syntax.Rendered 40 entries
          raw = Layout.setMode Layout.sequential rendered Syntax.Raw
          freshRaw = Layout.ofEntriesWith Layout.sequential Syntax.Raw 40 entries
          back = Layout.setMode Layout.sequential raw Syntax.Rendered
      assertEqual "mode raw" Syntax.Raw (Layout.mode raw)
      assertEqual "raw lines" (everything freshRaw) (everything raw)
      assertEqual "back to rendered" (everything rendered) (everything back)
  , testCase "resize matches a fresh layout" $ do
      let entries =
            [ Transcript.Assistant
                (Just Provider.Claude)
                ReplyFormat.Markdown
                "a long reply that wraps over several rows"
            , Transcript.Tool {id = "t", line = "Bash running"}
            , Transcript.User "hello there"
            , Transcript.Notice "greeting"
            ]
          resized = Layout.resize Layout.sequential (Layout.ofEntries Layout.sequential 80 entries) 12
      assertEqual
        "lines"
        (everything (Layout.ofEntries Layout.sequential 12 entries))
        (everything resized)
  , testCase "parallel map gives the same layout" $ do
      let reversedTwice = Layout.Map (\apply items -> reverse (map apply (reverse items)))
          entries = notices 50
      assertEqual
        "lines"
        (everything (Layout.ofEntries Layout.sequential 20 entries))
        (everything (Layout.ofEntries reversedTwice 20 entries))
  , testCase "replacing a tool keeps the total consistent" $ do
      let layout =
            Layout.ofEntries
              Layout.sequential
              10
              [Transcript.Tool {id = "t", line = "short"}, Transcript.Notice "n"]
          replaced = fromJust (Layout.replaceTool layout "t" "a much longer tool line")
      assertEqual "total" (length (everything replaced)) (Layout.total replaced)
      assertEqual "missing tool" Nothing (Layout.replaceTool layout "x" "-")
  , testCase "window shows the scrolled slice" $ do
      let layout = Layout.ofEntries Layout.sequential 20 (notices 10)
      assertEqual "newest" ["1", "0"] (map Transcript.lineText (Layout.window layout 2 0))
      assertEqual "scrolled" ["3", "2"] (map Transcript.lineText (Layout.window layout 2 2))
  ]
