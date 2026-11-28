module Blog.Org
  ( renderOrg
  , renderOrgFragment
  ) where

import Data.Char (isAlpha, isAlphaNum, isDigit)
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Org qualified as Org
import Data.Text (Text)
import Data.Text qualified as T
import Text.Blaze.Html5 (Html, (!))
import Text.Blaze.Html5 qualified as H
import Text.Blaze.Html5.Attributes qualified as A

renderOrg :: Text -> Html
renderOrg raw = case Org.org (normalizeOrg raw) of
  Just (Org.OrgFile _ doc) -> renderDoc 1 doc
  Nothing                  -> H.toHtml raw

renderOrgFragment :: Text -> Html
renderOrgFragment = renderOrg

renderDoc :: Int -> Org.OrgDoc -> Html
renderDoc depth (Org.OrgDoc blocks sections) = do
  mapM_ (withIndent depth renderBlock) blocks
  mapM_ (renderSection depth) sections

renderSection :: Int -> Org.Section -> Html
renderSection depth (Org.Section _ _ heading _ _ _ _ _ _ doc) = do
  renderHeading depth heading
  renderDoc (depth + 1) doc

renderHeading :: Int -> NonEmpty Org.Words -> Html
renderHeading depth ws = tag (renderWords ws)
  where
    tag = case min depth 6 of
      1 -> H.h1
      2 -> H.h2
      3 -> H.h3
      4 -> H.h4
      5 -> H.h5
      _ -> H.h6

withIndent :: Int -> (a -> Html) -> a -> Html
withIndent depth render x
  | depth <= 1 = render x
  | otherwise =
      H.div ! A.class_ (H.toValue ("org-indent-" <> show (min depth 6 :: Int))) $ render x

renderBlock :: Org.Block -> Html
renderBlock b = case b of
  Org.Quote t      -> H.blockquote $ mapM_ (H.p . H.toHtml) (T.splitOn "\n\n" t)
  Org.Example t    -> H.pre (H.toHtml t)
  Org.Code ml t    -> renderCode ml t
  Org.List items   -> renderList items
  Org.Table rows   -> renderTable rows
  Org.Paragraph ws -> H.p (renderWords ws)

renderList :: Org.ListItems -> Html
renderList (Org.ListItems t items) = tag ! A.class_ cls $ mapM_ renderItem items
  where
    (tag, cls) = case t of
      Org.Numbered -> (H.ol, "org-ol")
      Org.Bulleted -> (H.ul, "org-ul org-bulleted")
      Org.Plussed  -> (H.ul, "org-ul org-plussed")
    renderItem (Org.Item ws next) =
      H.li $ renderWords ws <> maybe mempty renderList next

renderCode :: Maybe Org.Language -> Text -> Html
renderCode ml t =
  H.div ! A.class_ "org-src-container" $
    H.pre ! A.class_ (H.toValue cls) $
      H.toHtml t
  where
    cls = T.unwords ("src" : maybe [] (\(Org.Language l) -> ["src-" <> l]) ml)

renderTable :: NonEmpty Org.Row -> Html
renderTable rows = H.table $ do
  H.thead $ H.tr $ maybe mempty (mapM_ headerCell) header
  H.tbody $ mapM_ bodyRow rest
  where
    (header, rest) = splitHeader (toList rows)
    splitHeader []               = (Nothing, [])
    splitHeader (Org.Break : r)  = splitHeader r
    splitHeader (Org.Row cs : r) = (Just cs, r)

    headerCell Org.Empty       = H.th ! A.scope "col" $ mempty
    headerCell (Org.Column ws) = H.th ! A.scope "col" $ renderWords ws

    bodyRow Org.Break    = mempty
    bodyRow (Org.Row cs) = H.tr $ mapM_ bodyCell cs

    bodyCell Org.Empty       = H.td mempty
    bodyCell (Org.Column ws) = H.td $ renderWords ws

renderWords :: NonEmpty Org.Words -> Html
renderWords (firstW :| rest) = renderWord firstW <> go firstW rest
  where
    go _ [] = mempty
    go prev (w : ws) = case prev of
      Org.Punct '(' -> renderWord w <> go w ws
      _ -> case w of
        Org.Punct '(' -> space <> renderWord w <> go w ws
        Org.Punct _   -> renderWord w <> go w ws
        _             -> space <> renderWord w <> go w ws
    space = H.toHtml (" " :: Text)

renderWord :: Org.Words -> Html
renderWord w = case w of
  Org.Bold t -> H.b (H.toHtml t)
  Org.Italic t -> H.i (H.toHtml t)
  Org.Highlight t -> H.code ! A.class_ "org-highlight" $ H.toHtml t
  Org.Underline t -> H.span ! A.style "text-decoration: underline;" $ H.toHtml t
  Org.Verbatim t -> H.toHtml t
  Org.Strike t -> H.span ! A.style "text-decoration: line-through;" $ H.toHtml t
  Org.Link (Org.URL u) mt
    | isSafeUrl u -> H.a ! A.href (H.toValue u) $ maybe mempty H.toHtml mt
    | otherwise -> maybe (H.toHtml u) H.toHtml mt
  Org.Image (Org.URL u)
    | isSafeUrl u -> H.figure (H.img ! A.src (H.toValue u))
    | otherwise -> H.toHtml u
  Org.Punct c -> H.toHtml (T.singleton c)
  Org.Plain t -> H.toHtml t

isSafeUrl :: Text -> Bool
isSafeUrl url = case scheme of
  Nothing -> True
  Just s  -> s `elem` ["http", "https", "mailto"]
  where
    cleaned = T.dropWhile (<= ' ') (T.filter (`notElem` ['\t', '\n', '\r']) url)
    scheme = case T.break (== ':') cleaned of
      (pre, rest)
        | T.null rest -> Nothing
        | T.any (`elem` ['/', '?', '#', '\\']) pre -> Nothing
        | isScheme pre -> Just (T.toLower pre)
        | otherwise -> Nothing
    isScheme p = case T.uncons p of
      Just (c, cs) -> isAlpha c && T.all schemeChar cs
      Nothing      -> False
    schemeChar c = isAlphaNum c || c == '+' || c == '-' || c == '.'

normalizeOrg :: Text -> Text
normalizeOrg = T.intercalate "\n" . fixLeadingBlock . go . T.splitOn "\n" . stripCR
  where
    stripCR :: Text -> Text
    stripCR = T.replace "\r" "\n" . T.replace "\r\n" "\n"

    go :: [Text] -> [Text]
    go = outside
      where
        outside (prev : cur : rest)
          | isBlockBegin prev = prev : inside (cur : rest)
          | needsBlank prev cur = prev : "" : outside (cur : rest)
          | otherwise = prev : outside (cur : rest)
        outside xs = xs

        inside (prev : cur : rest)
          | isBlockEnd prev = prev : outside (cur : rest)
          | otherwise = prev : inside (cur : rest)
        inside xs = xs

    needsBlank :: Text -> Text -> Bool
    needsBlank prev cur
      | blank prev = False
      | isBlockBegin cur = True
      | isHeading cur = True
      | isListItem cur = not (isListItem prev) && not (isHeading prev)
      | otherwise = False

    blank :: Text -> Bool
    blank = T.null . T.strip

    isBlockBegin :: Text -> Bool
    isBlockBegin = isBlockDirective "begin_"

    isBlockEnd :: Text -> Bool
    isBlockEnd = isBlockDirective "end_"

    isBlockDirective :: Text -> Text -> Bool
    isBlockDirective kw l =
      case T.stripPrefix ("#+" <> kw) (T.toLower (T.dropWhile (== ' ') l)) of
        Nothing   -> False
        Just rest -> any (afterKw rest) ["src", "quote", "example"]
      where
        afterKw rest name = case T.stripPrefix name rest of
          Just r  -> T.null r || T.head r == ' '
          Nothing -> False

    isHeading :: Text -> Bool
    isHeading l = case T.uncons l of
      Just ('*', _) ->
        let s = T.dropWhile (== '*') l
         in T.null s || T.head s == ' '
      _ -> False

    isListItem :: Text -> Bool
    isListItem l = case T.uncons (T.dropWhile (== ' ') l) of
      Just ('-', r) -> spaceHead r
      Just ('+', r) -> spaceHead r
      Just (c, _)
        | isDigit c ->
            let r = T.dropWhile isDigit (T.dropWhile (== ' ') l)
             in case T.uncons r of
                  Just (d, r2) | d == '.' || d == ')' -> spaceHead r2
                  _                                   -> False
      _ -> False
      where
        spaceHead r = case T.uncons r of
          Just (' ', _) -> True
          _             -> False

    fixLeadingBlock :: [Text] -> [Text]
    fixLeadingBlock ls =
      let (leadBlanks, rest0) = span blank ls
          (metaRun, rest1) = span isMetaLine rest0
       in case rest1 of
            (d : _)
              | isDirective d ->
                  if null metaRun
                    then leadBlanks <> ("#+blog_meta_guard: 1" : "" : rest1)
                    else leadBlanks <> metaRun <> ("" : rest1)
            _ -> ls
      where
        isDirective l =
          let s = T.dropWhile (== ' ') l
           in "#+" `T.isPrefixOf` s && not (isMetaLine s)

    isMetaLine :: Text -> Bool
    isMetaLine l = case T.stripPrefix "#+" l of
      Nothing -> False
      Just rest ->
        let (key, afterKey) = T.break (== ':') rest
         in not (T.null key) && case T.stripPrefix ": " afterKey of
              Just val -> not (T.null val)
              Nothing  -> False
