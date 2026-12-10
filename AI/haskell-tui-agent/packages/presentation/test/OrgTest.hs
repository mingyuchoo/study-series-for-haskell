module OrgTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Highlight
  ( Block (..)
  , Mode (..)
  , Span (..)
  , Style (..)
  , Table (..)
  , TableRow (..)
  , combine
  )
import Presentation.Highlight qualified as Highlight
import Presentation.Org qualified as Org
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
line = snd . lineFrom Org.start

lineFrom :: Org.State -> Text -> (Org.State, [(Style, Text)])
lineFrom state text = (next, [(span_.style, span_.text) | span_ <- spans])
  where
    (next, spans) = Org.highlight state text

document :: [Text] -> [[(Style, Text)]]
document = go Org.start
  where
    go state = \case
      [] -> []
      text : rest -> let (next, spans) = lineFrom state text in spans : go next rest

renderedDoc :: [Text] -> [Block]
renderedDoc = go Org.start
  where
    go state = \case
      [] -> Org.flush Rendered state
      text : rest ->
        let (next, blocks) = Org.step Rendered state text
         in blocks <> go next rest

after :: [Text] -> Org.State
after = foldl (\state text -> fst (Org.highlight state text)) Org.start

pieces :: [Text]
pieces =
  [ "a"
  , " "
  , "*"
  , "**"
  , "/"
  , "_"
  , "+"
  , "="
  , "~"
  , "#"
  , "#+"
  , "#+begin_src"
  , "#+end_src"
  , "#+begin_quote"
  , "#+end_quote"
  , "- "
  , "1. "
  , "[ ] "
  , "[["
  , "]["
  , "]]"
  , "["
  , "]"
  , ":"
  , "<"
  , ">"
  , "TODO"
  , "https://"
  , "h"
  , "세"
  , "-----"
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
            <$> elements [Org.start, after ["#+begin_src"], after ["#+begin_quote"]]
            <*> fragment
        )
      $ \(state, text) ->
        let spans = snd (Org.highlight state text)
         in (Text.concat (map (.text) spans), any (Text.null . (.text)) spans) === (text, False)
  , testCase "headings" $ do
      assertEqual "heading" [(Heading, "** Title")] (line "** Title")
      assertEqual
        "todo"
        [(Heading, "* "), (Todo, "TODO"), (Heading, " write")]
        (line "* TODO write")
      assertEqual "done" [(Heading, "* "), (Done, "DONE")] (line "* DONE")
      assertEqual "keyword needs a boundary" [(Heading, "* TODOS")] (line "* TODOS")
      assertEqual
        "bold at line start is not a heading"
        [(Marker, "*"), (Strong, "bold"), (Marker, "*")]
        (line "*bold*")
  , testCase "block structure" $ do
      assertEqual "keyword" [(Meta, "#+TITLE: Notes")] (line "#+TITLE: Notes")
      assertEqual "comment" [(Comment, "# hidden")] (line "# hidden")
      assertEqual "hash word is prose" [(Plain, "#hashtag")] (line "#hashtag")
      assertEqual "rule" [(Rule, "-----")] (line "-----")
      assertEqual "short dashes are prose" [(Plain, "---")] (line "---")
      assertEqual "fixed width" [(Code, ": output")] (line ": output")
      assertEqual "drawer" [(Meta, ":PROPERTIES:")] (line ":PROPERTIES:")
      assertEqual "bullet" [(Bullet, "-"), (Plain, " item")] (line "- item")
      assertEqual
        "ordered"
        [(Plain, "  "), (Bullet, "12."), (Plain, " step")]
        (line "  12. step")
      assertEqual "checkbox" [(Bullet, "- [X]"), (Plain, " done")] (line "- [X] done")
      assertEqual
        "indented star"
        [(Plain, " "), (Bullet, "*"), (Plain, " item")]
        (line " * item")
  , testCase "source blocks carry across lines" $
      assertEqual
        "lines"
        [ [(Marker, "#+BEGIN_SRC haskell")]
        , [(CodeBlock, "main = *not bold*")]
        , [(CodeBlock, "#+end_example")]
        , [(Marker, "  #+end_src")]
        , [(Marker, "*"), (Strong, "bold"), (Marker, "*")]
        ]
        ( document
            ["#+BEGIN_SRC haskell", "main = *not bold*", "#+end_example", "  #+end_src", "*bold*"]
        )
  , testCase "quote blocks keep inline markup" $
      assertEqual
        "lines"
        [ [(Marker, "#+begin_quote")]
        , [(Quote, "said "), (Marker, "/"), (Emphasis, "so"), (Marker, "/")]
        , [(Marker, "#+end_quote")]
        , [(Plain, "after")]
        ]
        (document ["#+begin_quote", "said /so/", "#+end_quote", "after"])
  , testCase "unknown blocks stay prose" $
      assertEqual
        "lines"
        [[(Marker, "#+begin_center")], [(Plain, "middle")], [(Marker, "#+end_center")]]
        (document ["#+begin_center", "middle", "#+end_center"])
  , testCase "inline styles" $ do
      assertEqual
        "emphasis"
        [ (Marker, "*")
        , (Strong, "a b")
        , (Marker, "*")
        , (Plain, " ")
        , (Marker, "/")
        , (Emphasis, "c")
        , (Marker, "/")
        , (Plain, " ")
        , (Marker, "_")
        , (Underline, "d")
        , (Marker, "_")
        , (Plain, " ")
        , (Marker, "+")
        , (Strike, "e")
        , (Marker, "+")
        ]
        (line "*a b* /c/ _d_ +e+")
      assertEqual
        "code"
        [(Plain, "run "), (Code, "~make test~"), (Plain, " or "), (Code, "=x=y="), (Plain, ".")]
        (line "run ~make test~ or =x=y=.")
      assertEqual
        "described link"
        [ (Plain, "see ")
        , (Marker, "[[")
        , (Url, "https://x.y")
        , (Marker, "][")
        , (Link, "docs")
        , (Marker, "]]")
        ]
        (line "see [[https://x.y][docs]]")
      assertEqual
        "plain link"
        [(Marker, "[["), (Url, "file:a.org"), (Marker, "]]")]
        (line "[[file:a.org]]")
      assertEqual
        "bare url drops trailing punctuation"
        [(Plain, "at "), (Url, "https://x.y/z"), (Plain, ".")]
        (line "at https://x.y/z.")
      assertEqual "angle link" [(Url, "<https://x.y>")] (line "<https://x.y>")
  , testCase "very long lines keep one base colour" $ do
      let long = "*" <> Text.replicate Highlight.maxHighlightBytes "x" <> "*"
          source = after ["#+begin_src"]
      assertEqual "prose" [(Plain, long)] (line long)
      assertEqual "code" (source, [(CodeBlock, long)]) (lineFrom source long)
  , testCase "ambiguous markers stay plain" $ do
      assertEqual "arithmetic" [(Plain, "2 * 3 * 4")] (line "2 * 3 * 4")
      assertEqual "sums" [(Plain, "1 + 2 + 3")] (line "1 + 2 + 3")
      assertEqual "snake case" [(Plain, "snake_case_name")] (line "snake_case_name")
      assertEqual "fraction" [(Plain, "a/b/c")] (line "a/b/c")
      assertEqual "assignment" [(Plain, "x = 1, y = 2")] (line "x = 1, y = 2")
      assertEqual "unclosed" [(Plain, "say *open")] (line "say *open")
      assertEqual "closer inside a word" [(Plain, "say *a*b")] (line "say *a*b")
      assertEqual "unclosed link" [(Plain, "[[a][b")] (line "[[a][b")
      assertEqual "word starting with h" [(Plain, "hello http")] (line "hello http")
  , testCase "rendered mode hides org markers and formats blocks" $ do
      assertEqual
        "heading with todo"
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content = [Span Todo "TODO", Span Heading2 " ship ", Span (combine Heading2 Code) "app"]
            }
        ]
        (renderedDoc ["** TODO ship ~app~"])
      assertEqual
        "src and quote blocks"
        [ FenceOpen {prefix = [], label = "haskell"}
        , Wrapped
            { firstPrefix = [Span Marker "│ "]
            , nextPrefix = [Span Marker "│ "]
            , content = [Span CodeBlock "x = 1"]
            }
        , FenceClose {prefix = []}
        , Omit
        , Wrapped
            { firstPrefix = [Span Marker "│ "]
            , nextPrefix = [Span Marker "│ "]
            , content = [Span Quote "said ", Span (combine Quote Emphasis) "so"]
            }
        , Omit
        ]
        ( renderedDoc
            [ "#+BEGIN_SRC haskell"
            , "x = 1"
            , "#+END_SRC"
            , "#+begin_quote"
            , "said /so/"
            , "#+end_quote"
            ]
        )
      assertEqual
        "links and checkboxes"
        [ Wrapped
            { firstPrefix = [Span CheckPartial "⊟ "]
            , nextPrefix = [Span Plain "  "]
            , content =
                [ Span Link "docs"
                , Span Marker " ("
                , Span Url "https://x.y"
                , Span Marker ")"
                ]
            }
        ]
        (renderedDoc ["- [-] [[https://x.y][docs]]"])
  , testCase "rendered mode parses org tables" $ do
      assertEqual
        "table with header rule"
        [ TableBlock
            Table
              { alignments = []
              , rows =
                  [ HeaderRow [[Span Plain "Item"], [Span Strong "Count"]]
                  , DividerRow
                  , BodyRow [[Span Plain "apple"], [Span Plain "3"]]
                  ]
              }
        ]
        (renderedDoc ["| Item | *Count* |", "|------+---------|", "| apple | 3 |"])
      assertEqual
        "table without header rule"
        [ TableBlock
            Table
              { alignments = []
              , rows =
                  [ BodyRow [[Span Plain "a"], [Span Plain "b"]]
                  , BodyRow [[Span Plain "c"], [Span Plain "d"]]
                  ]
              }
        ]
        (renderedDoc ["| a | b |", "| c | d |"])
  ]
