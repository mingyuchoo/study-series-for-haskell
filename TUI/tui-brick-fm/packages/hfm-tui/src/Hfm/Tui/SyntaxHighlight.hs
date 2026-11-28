{-# LANGUAGE OverloadedStrings #-}

module Hfm.Tui.SyntaxHighlight
    ( detectLanguage
    , limitLines
    , renderHighlightedContent
    , renderPlainText
    ) where

import           Brick

import qualified Data.Text             as T

import           Hfm.Application.State (maxPreviewLines)
import           Hfm.Tui.Name          (Name)
import           Hfm.Tui.Text          (expandTabs)

import           Skylighting

import           System.FilePath       (takeExtension)

import           Text.Printf           (printf)

detectLanguage :: FilePath -> Maybe Syntax
detectLanguage path =
  let ext = T.pack $ takeExtension path
   in lookupSyntax ext defaultSyntaxMap

limitLines :: T.Text -> [T.Text]
limitLines content = take maxPreviewLines $ T.lines content

tokenAttr :: TokenType -> AttrName
tokenAttr KeywordTok  = attrName "syntax.keyword"
tokenAttr DataTypeTok = attrName "syntax.type"
tokenAttr DecValTok   = attrName "syntax.number"
tokenAttr BaseNTok    = attrName "syntax.number"
tokenAttr FloatTok    = attrName "syntax.number"
tokenAttr ConstantTok = attrName "syntax.number"
tokenAttr CharTok     = attrName "syntax.string"
tokenAttr StringTok   = attrName "syntax.string"
tokenAttr CommentTok  = attrName "syntax.comment"
tokenAttr OtherTok    = attrName "syntax.function"
tokenAttr FunctionTok = attrName "syntax.function"
tokenAttr VariableTok = attrName "syntax.function"
tokenAttr _           = attrName "default"

renderPlainText :: [T.Text] -> Widget Name
renderPlainText textLines =
  vBox $ zipWith addLineNumber [1 ..] textLines
  where
    addLineNumber :: Int -> T.Text -> Widget Name
    addLineNumber n line =
      hBox
        [ withAttr
            (attrName "syntax.lineNumber")
            (str $ printf "%3d | " n)
        , txt (if T.null line then " " else expandTabs line)
        ]

renderTokenLine :: Int -> SourceLine -> Widget Name
renderTokenLine lineNum tokens =
  hBox
    [ withAttr
        (attrName "syntax.lineNumber")
        (str $ printf "%3d | " lineNum)
    , hBox $ map renderToken tokens
    ]
  where
    renderToken :: Token -> Widget Name
    renderToken (tokenType, text) =
      withAttr (tokenAttr tokenType) (txt text)

renderHighlightedContent :: FilePath -> T.Text -> Widget Name
renderHighlightedContent path content =
  let contentLines = map expandTabs (limitLines content)
   in case detectLanguage path of
        Nothing -> renderPlainText contentLines
        Just syntax ->
          let config = TokenizerConfig defaultSyntaxMap False
           in case tokenize config syntax (T.unlines contentLines) of
                Left _err -> renderPlainText contentLines
                Right sourceLines ->
                  vBox $ zipWith renderTokenLine [1 ..] sourceLines
