module Presentation.Ansi
  ( Paint (..)
  , plain
  , attr
  , line
  , text
  ) where

import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Read qualified as Read
import Graphics.Vty.Attributes (Attr, Color)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Transcript (Segment (Segment))
import Presentation.Transcript qualified as Transcript

data Paint = Paint
  { fore :: Maybe Color
  , back :: Maybe Color
  , bold :: Bool
  , dim :: Bool
  , italic :: Bool
  , underline :: Bool
  , inverse :: Bool
  }
  deriving stock (Eq, Show)

plain :: Paint
plain =
  Paint
    { fore = Nothing
    , back = Nothing
    , bold = False
    , dim = False
    , italic = False
    , underline = False
    , inverse = False
    }

attr :: Paint -> Attr
attr paint = foldl Attributes.withStyle coloured styles
  where
    fronted = maybe Attributes.defAttr (Attributes.withForeColor Attributes.defAttr) paint.fore
    coloured = maybe fronted (Attributes.withBackColor fronted) paint.back
    styles =
      [ style
      | (enabled, style) <-
          [ (paint.bold, Attributes.bold)
          , (paint.dim, Attributes.dim)
          , (paint.italic, Attributes.italic)
          , (paint.underline, Attributes.underline)
          , (paint.inverse, Attributes.reverseVideo)
          ]
      , enabled
      ]

escape :: Char
escape = '\ESC'

bell :: Char
bell = '\BEL'

tabWidth :: Int
tabWidth = 4

palette :: Int -> Maybe Color
palette index
  | index < 0 || index > 255 = Nothing
  | index < 16 = Just (Attributes.ISOColor (fromIntegral index))
  | otherwise = Just (Attributes.Color240 (fromIntegral (index - 16)))

extended :: [Int] -> Maybe (Color, [Int])
extended = \case
  5 : index : rest -> (,rest) <$> palette index
  2 : red : green : blue : rest
    | all (\part -> part >= 0 && part <= 255) [red, green, blue] ->
        Just (Attributes.rgbColor red green blue, rest)
  _ -> Nothing

render :: Paint -> [Int] -> Paint
render paint = \case
  [] -> paint
  38 : rest -> case extended rest of
    Just (color, following) -> render paint {fore = Just color} following
    Nothing -> paint
  48 : rest -> case extended rest of
    Just (color, following) -> render paint {back = Just color} following
    Nothing -> paint
  code : rest -> render (single paint code) rest

single :: Paint -> Int -> Paint
single paint code
  | code == 0 = plain
  | code == 1 = paint {bold = True}
  | code == 2 = paint {dim = True}
  | code == 3 = paint {italic = True}
  | code == 4 = paint {underline = True}
  | code == 7 = paint {inverse = True}
  | code == 22 = paint {bold = False, dim = False}
  | code == 23 = paint {italic = False}
  | code == 24 = paint {underline = False}
  | code == 27 = paint {inverse = False}
  | code >= 30 && code <= 37 = paint {fore = palette (code - 30)}
  | code == 39 = paint {fore = Nothing}
  | code >= 40 && code <= 47 = paint {back = palette (code - 40)}
  | code == 49 = paint {back = Nothing}
  | code >= 90 && code <= 97 = paint {fore = palette (code - 90 + 8)}
  | code >= 100 && code <= 107 = paint {back = palette (code - 100 + 8)}
  | otherwise = paint

codes :: Text -> [Int]
codes parameters
  | Text.null parameters = [0]
  | otherwise =
      mapMaybe
        number
        (Text.split (\character -> character == ';' || character == ':') parameters)
  where
    number part
      | Text.null part = Just 0
      | otherwise = case Read.decimal part of
          Right (value, rest) | Text.null rest -> Just value
          _ -> Nothing

afterString :: Text -> Text
afterString source = case Text.uncons ended of
  Just (character, rest)
    | character == bell -> rest
    | otherwise -> Text.drop 1 rest
  Nothing -> Text.empty
  where
    ended = Text.dropWhile (\character -> character /= bell && character /= escape) source

sequenced :: Paint -> Text -> (Paint, Text)
sequenced paint source = case Text.uncons source of
  Just ('[', rest) ->
    let (parameters, ending) = Text.break final rest
     in case Text.uncons ending of
          Just ('m', following) -> (render paint (codes parameters), following)
          Just (_, following) -> (paint, following)
          Nothing -> (paint, Text.empty)
  Just (']', rest) -> (paint, afterString rest)
  Just (_, rest) -> (paint, rest)
  Nothing -> (paint, Text.empty)
  where
    final character = character >= '@' && character <= '~'

shown :: Text -> Text
shown = Transcript.printable . Text.replace "\t" (Text.replicate tabWidth " ")

pieces :: Paint -> Text -> (Paint, [Segment])
pieces paint source = case Text.break (== escape) source of
  (before, rest)
    | Text.null rest -> (paint, written before)
    | otherwise ->
        let (changed, following) = sequenced paint (Text.drop 1 rest)
            (final, more) = pieces changed following
         in (final, written before <> more)
  where
    written part = [Segment (attr paint) (shown part) | not (Text.null (shown part))]

merged :: [Segment] -> [Segment]
merged = \case
  first : second : rest
    | first.attr == second.attr ->
        merged (Segment first.attr (first.text <> second.text) : rest)
    | otherwise -> first : merged (second : rest)
  short -> short

line :: Paint -> Text -> (Paint, [Segment])
line paint source = (final, merged segments)
  where
    (overwritten, visible) = Text.breakOnEnd "\r" (Text.dropWhileEnd (== '\r') source)
    (carried, _) = pieces paint overwritten
    (final, segments) = pieces carried visible

text :: [Segment] -> Text
text = Text.concat . map (.text)
