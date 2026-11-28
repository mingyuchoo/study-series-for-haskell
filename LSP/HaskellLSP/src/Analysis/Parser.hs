{-# LANGUAGE DeriveGeneric     #-}
{-# LANGUAGE OverloadedStrings #-}

module Analysis.Parser
    ( Declaration (..)
    , Export (..)
    , Import (..)
    , ParseError (..)
    , ParsedModule (..)
    , SymbolInfo (..)
    , parseModule
    , printModule
    , resolveSymbol
    , symbolsInScope
    ) where

import           Data.Char                   (isAlpha, isAlphaNum)
import           Data.Text                   (Text)
import qualified Data.Text                   as T

import           Flow                        ((<|))

import           GHC.Generics                (Generic)

import           Language.LSP.Protocol.Types (Location (..), Position (..),
                                              Range (..), SymbolKind (..), Uri)

data ParsedModule = ParsedModule { pmSource       :: Text
                                 , pmDeclarations :: [Declaration]
                                 , pmImports      :: [Import]
                                 , pmExports      :: Maybe [Export]
                                 }
     deriving (Eq, Generic, Show)

data Declaration = Declaration { declName     :: Text
                               , declType     :: Maybe Text
                               , declKind     :: SymbolKind
                               , declRange    :: Range
                               , declChildren :: [Declaration]
                               }
     deriving (Eq, Generic, Show)

data Import = Import { importModule    :: Text
                     , importQualified :: Bool
                     , importAs        :: Maybe Text
                     , importList      :: Maybe [Text]
                     }
     deriving (Eq, Generic, Show)

data Export = Export { exportName :: Text
                     , exportKind :: SymbolKind
                     }
     deriving (Eq, Generic, Show)

data ParseError = ParseError { parseErrorMessage :: Text
                             , parseErrorRange   :: Maybe Range
                             }
     deriving (Eq, Generic, Show)

data SymbolInfo = SymbolInfo { symName          :: Text
                             , symType          :: Maybe Text
                             , symKind          :: SymbolKind
                             , symLocation      :: Location
                             , symDocumentation :: Maybe Text
                             }
     deriving (Eq, Generic, Show)

data ParserState = ParserState { psInput  :: Text
                               , psLine   :: Int
                               , psColumn :: Int
                               , psOffset :: Int
                               }
     deriving (Eq, Show)

parseModule :: Text -> Either ParseError ParsedModule
parseModule sourceText =
  case runSimpleParser sourceText of
    Left err     -> Left err
    Right result -> Right result

runSimpleParser :: Text -> Either ParseError ParsedModule
runSimpleParser sourceText = do
  let linesOfCode = T.lines sourceText

  case validateBasicSyntax linesOfCode of
    Just err -> Left err
    Nothing -> do
      let imports = parseImports linesOfCode
      let exports = parseExports linesOfCode
      let declarations = parseDeclarations linesOfCode

      Right <|
        ParsedModule
          { pmSource = sourceText
          , pmDeclarations = declarations
          , pmImports = imports
          , pmExports = exports
          }

validateBasicSyntax :: [Text] -> Maybe ParseError
validateBasicSyntax linesOfCode =
  let numberedLines = zip [0 ..] linesOfCode
      syntaxChecks = concatMap checkBasicLineSyntax numberedLines
   in case syntaxChecks of
        []        -> Nothing
        (err : _) -> Just err

checkBasicLineSyntax :: (Int, Text) -> [ParseError]
checkBasicLineSyntax (lineNum, line) =
  checkSeverelyMalformed lineNum line <> checkInvalidModuleDecl lineNum line

checkSeverelyMalformed :: Int -> Text -> [ParseError]
checkSeverelyMalformed lineNum line =
  let trimmed = T.strip line
   in if not (T.null trimmed)
        && not (T.isPrefixOf "--" trimmed)
        && T.any (\c -> c `elem` ("\0\1\2\3\4\5\6\7\8" :: String)) line
        then
          [ ParseError
              "Invalid control characters in source code"
              ( Just <|
                  Range
                    (Position (fromIntegral lineNum) 0)
                    (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
              )
          ]
        else []

checkInvalidModuleDecl :: Int -> Text -> [ParseError]
checkInvalidModuleDecl lineNum line =
  let trimmed = T.strip line
   in if T.isPrefixOf "module " trimmed
        then case T.words trimmed of
          ["module"] ->
            [ ParseError
                "Incomplete module declaration"
                ( Just <|
                    Range
                      (Position (fromIntegral lineNum) 0)
                      (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
                )
            ]
          ("module" : name : _) ->
            if not (isValidModuleName name)
              then
                [ ParseError
                    ("Invalid module name: " <> name)
                    ( Just <|
                        Range
                          (Position (fromIntegral lineNum) 7)
                          (Position (fromIntegral lineNum) (fromIntegral <| 7 + T.length name))
                    )
                ]
              else []
          _ -> []
        else []

isValidModuleName :: Text -> Bool
isValidModuleName name =
  not (T.null name)
    && T.all (\c -> isAlphaNum c || c == '.' || c == '_') name
    && isAlpha (T.head name)

parseImports :: [Text] -> [Import]
parseImports linesOfCode =
  let importLines = filter (T.isPrefixOf "import ") linesOfCode
   in map parseImportLine importLines

parseImportLine :: Text -> Import
parseImportLine line =
  let tokens = T.words line
      isQualified = "qualified" `elem` tokens
      moduleName = case dropWhile (/= "import") tokens of
        ("import" : "qualified" : name : _) -> name
        ("import" : name : _)               -> name
        _                                   -> "Unknown"
      asName = case dropWhile (/= "as") tokens of
        ("as" : name : _) -> Just name
        _                 -> Nothing
   in Import
        { importModule = moduleName
        , importQualified = isQualified
        , importAs = asName
        , importList = Nothing
        }

parseExports :: [Text] -> Maybe [Export]
parseExports linesOfCode =
  let moduleLines = filter (T.isPrefixOf "module ") linesOfCode
   in case moduleLines of
        [] -> Nothing
        (line : _) ->
          if T.isInfixOf "(" line && T.isInfixOf ")" line
            then Just [Export "example" SymbolKind_Function]
            else Nothing

parseDeclarations :: [Text] -> [Declaration]
parseDeclarations linesOfCode =
  let numberedLines = zip [0 ..] linesOfCode
      functionDecls = concatMap parseFunctionDecl numberedLines
      dataDecls = concatMap parseDataDecl numberedLines
      typeDecls = concatMap parseTypeDecl numberedLines
      classDecls = concatMap parseClassDecl numberedLines
   in functionDecls <> dataDecls <> typeDecls <> classDecls

parseFunctionDecl :: (Int, Text) -> [Declaration]
parseFunctionDecl (lineNum, line) =
  let trimmed = T.strip line
   in if isFunctionDeclaration trimmed
        then case T.words trimmed of
          (name : _) ->
            let range =
                  Range
                    (Position (fromIntegral lineNum) 0)
                    (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
             in [Declaration name Nothing SymbolKind_Function range []]
          _ -> []
        else []

isFunctionDeclaration :: Text -> Bool
isFunctionDeclaration line =
  let trimmed = T.strip line
   in not (T.null trimmed)
        && not (T.isPrefixOf "--" trimmed)
        && not (T.isPrefixOf "import " trimmed)
        && not (T.isPrefixOf "module " trimmed)
        && not (T.isPrefixOf "data " trimmed)
        && not (T.isPrefixOf "type " trimmed)
        && not (T.isPrefixOf "class " trimmed)
        && not (T.isPrefixOf "instance " trimmed)
        && T.isInfixOf "::" trimmed
        && case T.words trimmed of
          (name : _) -> isValidIdentifier name
          _          -> False

parseDataDecl :: (Int, Text) -> [Declaration]
parseDataDecl (lineNum, line) =
  let trimmed = T.strip line
   in if T.isPrefixOf "data " trimmed
        then case T.words trimmed of
          ("data" : name : _) ->
            let range =
                  Range
                    (Position (fromIntegral lineNum) 0)
                    (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
             in [Declaration name Nothing SymbolKind_Struct range []]
          _ -> []
        else []

parseTypeDecl :: (Int, Text) -> [Declaration]
parseTypeDecl (lineNum, line) =
  let trimmed = T.strip line
   in if T.isPrefixOf "type " trimmed
        then case T.words trimmed of
          ("type" : name : _) ->
            let range =
                  Range
                    (Position (fromIntegral lineNum) 0)
                    (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
             in [Declaration name Nothing SymbolKind_Class range []]
          _ -> []
        else []

parseClassDecl :: (Int, Text) -> [Declaration]
parseClassDecl (lineNum, line) =
  let trimmed = T.strip line
   in if T.isPrefixOf "class " trimmed
        then case T.words trimmed of
          ("class" : name : _) ->
            let range =
                  Range
                    (Position (fromIntegral lineNum) 0)
                    (Position (fromIntegral lineNum) (fromIntegral <| T.length line))
             in [Declaration name Nothing SymbolKind_Class range []]
          _ -> []
        else []

isValidIdentifier :: Text -> Bool
isValidIdentifier name =
  not (T.null name)
    && isAlpha (T.head name)
    && T.all (\c -> isAlphaNum c || c == '_' || c == '\'') name

resolveSymbol :: ParsedModule -> Position -> Maybe SymbolInfo
resolveSymbol parsedModule position =
  let declarations = pmDeclarations parsedModule
      matchingDecls = filter (positionInRange position . declRange) declarations
   in case matchingDecls of
        [] -> Nothing
        (decl : _) -> Just <| declarationToSymbolInfo decl (createDummyUri "file:///dummy.hs")

symbolsInScope :: ParsedModule -> Position -> [SymbolInfo]
symbolsInScope parsedModule _position =
  let declarations = pmDeclarations parsedModule
      imports = pmImports parsedModule
      declSymbols =
        map
          (\decl -> declarationToSymbolInfo decl (createDummyUri "file:///dummy.hs"))
          declarations
      importSymbols = concatMap importToSymbolInfos imports
   in declSymbols <> importSymbols

positionInRange :: Position -> Range -> Bool
positionInRange pos range =
  let Position line char = pos
      Range (Position startLine startChar) (Position endLine endChar) = range
   in (line > startLine || (line == startLine && char >= startChar))
        && (line < endLine || (line == endLine && char <= endChar))

declarationToSymbolInfo :: Declaration -> Uri -> SymbolInfo
declarationToSymbolInfo decl uri =
  SymbolInfo
    { symName = declName decl
    , symType = declType decl
    , symKind = declKind decl
    , symLocation = Location uri (declRange decl)
    , symDocumentation = Nothing
    }

importToSymbolInfos :: Import -> [SymbolInfo]
importToSymbolInfos imp =
  let dummyRange = Range (Position 0 0) (Position 0 (fromIntegral <| T.length <| importModule imp))
      dummyUri = createDummyUri "file:///dummy.hs"
   in [ SymbolInfo
          { symName = importModule imp
          , symType = Nothing
          , symKind = SymbolKind_Module
          , symLocation = Location dummyUri dummyRange
          , symDocumentation = Nothing
          }
      ]

createDummyUri :: Text -> Uri
createDummyUri uriText =
  case T.unpack uriText of
    str -> read ("\"" <> str <> "\"")

printModule :: ParsedModule -> Text
printModule parsedModule =
  let exportsText = case pmExports parsedModule of
        Nothing -> ""
        Just exports -> "(" <> T.intercalate ", " (map exportName exports) <> ")"

      importsText = T.unlines <| map printImport (pmImports parsedModule)

      declsText = T.unlines <| map printDeclaration (pmDeclarations parsedModule)
   in "module Module" <> exportsText <> " where\n\n" <> importsText <> "\n" <> declsText

printImport :: Import -> Text
printImport imp =
  let qualText = if importQualified imp then "qualified " else ""
      asText = case importAs imp of
        Nothing    -> ""
        Just alias -> " as " <> alias
   in "import " <> qualText <> importModule imp <> asText

printDeclaration :: Declaration -> Text
printDeclaration decl =
  case declKind decl of
    SymbolKind_Function -> declName decl <> " = undefined"
    SymbolKind_Class    -> "data " <> declName decl
    _                   -> declName decl
