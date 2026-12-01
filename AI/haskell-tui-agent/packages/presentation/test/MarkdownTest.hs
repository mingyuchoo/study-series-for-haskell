module MarkdownTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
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
  ]
