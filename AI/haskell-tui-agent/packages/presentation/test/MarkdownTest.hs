module MarkdownTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Highlight
  ( Alignment (..)
  , Block (..)
  , Mode (..)
  , Span (..)
  , Table (..)
  , TableRow (..)
  , combine
  )
import Presentation.Markdown (Style (..))
import Presentation.Markdown qualified as Markdown
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)
import Test.Tasty.QuickCheck
  ( Gen
  , chooseInt
  , elements
  , forAll
  , testProperty
  , vectorOf
  , (===)
  )

line :: Text -> [(Style, Text)]
line = snd . lineFrom Markdown.start

lineFrom :: Markdown.State -> Text -> (Markdown.State, [(Style, Text)])
lineFrom state text = (next, [(span_.style, span_.text) | span_ <- spans])
  where
    (next, spans) = Markdown.highlight state text

document :: [Text] -> [[(Style, Text)]]
document = go Markdown.start
  where
    go state = \case
      [] -> []
      text : rest -> let (next, spans) = lineFrom state text in spans : go next rest

renderedDoc :: [Text] -> [Block]
renderedDoc = go Markdown.start
  where
    go state = \case
      [] -> Markdown.flush Rendered state
      text : rest ->
        let (next, blocks) = Markdown.step Rendered state text
         in blocks <> go next rest

pieces :: [Text]
pieces =
  [ "a"
  , " "
  , "**"
  , "*"
  , "_"
  , "__"
  , "`"
  , "``"
  , "```"
  , "~~~"
  , "#"
  , "# "
  , "- "
  , "1. "
  , "> "
  , "["
  , "]"
  , "("
  , ")"
  , "!"
  , "<"
  , ">"
  , "\\"
  , "http://"
  , "h"
  , "세"
  , "---"
  ]

fragment :: Gen Text
fragment = do
  count <- chooseInt (0, 12)
  Text.concat <$> vectorOf count (elements pieces)

tests :: [TestTree]
tests =
  [ testProperty "spans reproduce the line exactly"
      $ forAll
        ( (,)
            <$> elements [Markdown.start, fst (Markdown.highlight Markdown.start "```")]
            <*> fragment
        )
      $ \(state, text) ->
        let spans = snd (Markdown.highlight state text)
         in (Text.concat (map (.text) spans), any (Text.null . (.text)) spans) === (text, False)
  , testCase "block structure" $ do
      assertEqual "heading" [(Heading, "## Title")] (line "## Title")
      assertEqual "hash word is prose" [(Plain, "#hashtag")] (line "#hashtag")
      assertEqual "rule" [(Rule, "- - -")] (line "- - -")
      assertEqual
        "bullet"
        [(Bullet, "-"), (Plain, " item")]
        (line "- item")
      assertEqual
        "ordered"
        [(Plain, "  "), (Bullet, "12."), (Plain, " step")]
        (line "  12. step")
      assertEqual
        "quote"
        [(Marker, "> "), (Quote, "said "), (Marker, "*"), (Emphasis, "so"), (Marker, "*")]
        (line "> said *so*")
  , testCase "fenced code carries across lines" $
      assertEqual
        "lines"
        [ [(Marker, "```haskell")]
        , [(CodeBlock, "main = **not bold**")]
        , [(CodeBlock, "``")]
        , [(Marker, "```")]
        , [(Marker, "**"), (Strong, "bold"), (Marker, "**")]
        ]
        (document ["```haskell", "main = **not bold**", "``", "```", "**bold**"])
  , testCase "tilde fences need a matching closer" $
      assertEqual
        "lines"
        [[(Marker, "~~~~")], [(CodeBlock, "~~~")], [(Marker, "~~~~~")]]
        (document ["~~~~", "~~~", "~~~~~"])
  , testCase "inline styles" $ do
      assertEqual
        "code"
        [(Plain, "run "), (Code, "`make test`"), (Plain, " now")]
        (line "run `make test` now")
      assertEqual
        "double backticks"
        [(Code, "`` a ` b ``")]
        (line "`` a ` b ``")
      assertEqual
        "strong and emphasis"
        [ (Marker, "__")
        , (Strong, "a")
        , (Marker, "__")
        , (Plain, " ")
        , (Marker, "_")
        , (Emphasis, "b")
        , (Marker, "_")
        ]
        (line "__a__ _b_")
      assertEqual
        "link"
        [(Plain, "see "), (Link, "[docs]"), (Url, "(https://x.y)")]
        (line "see [docs](https://x.y)")
      assertEqual "image" [(Link, "![alt]"), (Url, "(a.png)")] (line "![alt](a.png)")
      assertEqual
        "bare url drops trailing punctuation"
        [(Plain, "at "), (Url, "https://x.y/z"), (Plain, ".")]
        (line "at https://x.y/z.")
      assertEqual "autolink" [(Url, "<https://x.y>")] (line "<https://x.y>")
  , testCase "very long lines keep one base colour" $ do
      let long = "**" <> Text.replicate Markdown.maxHighlightBytes "x" <> "**"
          fenced = fst (Markdown.highlight Markdown.start "```")
      assertEqual "prose" [(Plain, long)] (line long)
      assertEqual "code" (fenced, [(CodeBlock, long)]) (lineFrom fenced long)
  , testCase "ambiguous markers stay plain" $ do
      assertEqual "arithmetic" [(Plain, "2 * 3 * 4")] (line "2 * 3 * 4")
      assertEqual "snake case" [(Plain, "snake_case_name")] (line "snake_case_name")
      assertEqual "unclosed" [(Plain, "**open")] (line "**open")
      assertEqual "unclosed code" [(Plain, "`open")] (line "`open")
      assertEqual "escaped" [(Plain, "\\*not\\*")] (line "\\*not\\*")
      assertEqual "not a link" [(Plain, "[a] (b)")] (line "[a] (b)")
      assertEqual "word starting with h" [(Plain, "hello http")] (line "hello http")
  , testCase "rendered mode hides inline markers and composes styles" $ do
      assertEqual
        "heading with code"
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content =
                [ Span Heading2 "Using "
                , Span (combine Heading2 Code) "vty"
                , Span Heading2 " well"
                ]
            }
        ]
        (renderedDoc ["## Using `vty` well ##"])
      assertEqual
        "nested inline and escape"
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content =
                [ Span Strong "bold "
                , Span (combine Strong Emphasis) "both"
                , Span Plain " "
                , Span Strike "gone"
                , Span Plain " *lit*"
                ]
            }
        ]
        (renderedDoc ["**bold *both*** ~~gone~~ \\*lit\\*"])
      assertEqual
        "link hides raw url and carries link metadata"
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content =
                [ Span (LinkTo "https://x.y" Link) "docs"
                , Span (LinkTo "https://x.y" Marker) " ↗"
                ]
            }
        ]
        (renderedDoc ["[docs](https://x.y)"])
      assertEqual
        "sources links with nested brackets, parens in url, and reference definitions"
        [ Wrapped
            { firstPrefix = [Span Bullet "• "]
            , nextPrefix = [Span Plain "  "]
            , content =
                [ Span
                    (LinkTo "https://en.wikipedia.org/wiki/Haskell_(lang)" Link)
                    "[Guide] Haskell"
                , Span (LinkTo "https://en.wikipedia.org/wiki/Haskell_(lang)" Marker) " ↗"
                ]
            }
        , Wrapped
            { firstPrefix = [Span Bullet "[1] "]
            , nextPrefix = [Span Plain "    "]
            , content =
                [ Span (LinkTo "https://haskell.org" Link) "Haskell Home"
                , Span (LinkTo "https://haskell.org" Marker) " ↗"
                ]
            }
        ]
        ( renderedDoc
            [ "- [[Guide] Haskell](https://en.wikipedia.org/wiki/Haskell_(lang))"
            , "[1]: https://haskell.org \"Haskell Home\""
            ]
        )
      assertEqual
        "checkboxes and bullets"
        [ Wrapped
            { firstPrefix = [Span Bullet "☐ "]
            , nextPrefix = [Span Plain "  "]
            , content = [Span Plain "todo"]
            }
        , Wrapped
            { firstPrefix = [Span CheckDone "☑ "]
            , nextPrefix = [Span Plain "  "]
            , content = [Span Plain "done"]
            }
        , Wrapped
            { firstPrefix = [Span Plain "  ", Span Bullet "◦ "]
            , nextPrefix = [Span Plain "    "]
            , content = [Span Plain "nested"]
            }
        ]
        (renderedDoc ["- [ ] todo", "- [x] done", "  - nested"])
  , testCase "rendered mode parses gfm tables with alignment and escapes" $ do
      assertEqual
        "table"
        [ TableBlock
            Table
              { alignments = [AlignLeft, AlignCenter, AlignRight]
              , rows =
                  [ HeaderRow
                      [ [Span Plain "Name"]
                      , [Span Strong "Role"]
                      , [Span Plain "Age"]
                      ]
                  , DividerRow
                  , BodyRow
                      [ [Span Plain "a | b"]
                      , [Span Code "x|y"]
                      , [Span Plain "42"]
                      ]
                  ]
              }
        ]
        ( renderedDoc
            [ "| Name | **Role** | Age |"
            , "| :--- | :---: | ---: |"
            , "| a \\| b | `x|y` | 42 |"
            ]
        )
      assertEqual
        "non-delimiter falls back to prose then matches following table"
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content = [Span Plain "| not | header |"]
            }
        , TableBlock
            Table
              { alignments = [AlignLeft, AlignLeft]
              , rows =
                  [ HeaderRow [[Span Plain "A"], [Span Plain "B"]]
                  , DividerRow
                  , BodyRow [[Span Plain "1"], [Span Plain "2"]]
                  ]
              }
        ]
        ( renderedDoc
            [ "| not | header |"
            , "| A | B |"
            , "| --- | --- |"
            , "| 1 | 2 |"
            ]
        )
  ]
