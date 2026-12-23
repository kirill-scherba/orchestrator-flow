{-# LANGUAGE OverloadedStrings #-}
module Flow.Parser (parseFlow, quoted) where

import Control.Monad (void, when)
import Data.Aeson (eitherDecodeStrict')
import Data.Char (isAlphaNum, isAsciiUpper, isDigit)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (encodeUtf8)
import Data.Void (Void)
import Flow.AST
import Text.Megaparsec
import Text.Megaparsec.Char
import qualified Text.Megaparsec.Char.Lexer as L

type P = Parsec Void Text

parseFlow :: FilePath -> Text -> Either String Workflow
parseFlow path input =
    case parse (trivia *> (Workflow <$> some (located declaration)) <* spaces <* eof) path input of
        Left err -> Left (errorBundlePretty err)
        Right tree -> Right tree

located :: P a -> P (Located a)
located p = do
    a <- getOffset
    x <- p
    b <- getOffset
    pure (At (Span a b) x)

spaces :: P ()
spaces = skipMany (char ' ')

gap :: P ()
gap = void (some (char ' '))

end :: P ()
end = spaces *> (void eol <|> eof)

-- Leave documentation and the indentation of the next real line intact.
trivia :: P ()
trivia = skipMany $ try $ do
    spaces
    void eol <|> (char '#' *> notFollowedBy (char '#') *> rest *> end)
    where rest = takeWhileP Nothing (\c -> c /= '\n' && c /= '\r')

lineEnd :: P ()
lineEnd = end *> trivia

indent :: Int -> P ()
indent n = try (void (count n (char ' ')) <* notFollowedBy (char ' '))

ident, quoted, constantName :: P Text
ident = takeWhile1P (Just "identifier") (\c -> isAlphaNum c || c == '_')
quoted = do
    (raw, _) <- match (char '"' *> manyTill piece (char '"'))
    either fail pure (eitherDecodeStrict' (encodeUtf8 raw))
  where
    piece = (char '\\' *> noneOf ['\n','\r']) <|> noneOf ['\\','"','\n','\r']
constantName = T.cons <$> satisfy isAsciiUpper
    <*> takeWhileP Nothing (\c -> isAsciiUpper c || isDigit c || c == '_')

status :: P Status
status = Exact <$> quoted <|> Alias <$> ident

expr :: P Expr
expr = Reference <$> (char '$' *> constantName)
    <|> Literal <$> (quoted <|> takeWhile1P (Just "value") (\c -> c > ' ' && c `notElem` (",#$\"" :: String)))

comma :: P ()
comma = try (spaces *> char ',' *> spaces)

boolean :: P Bool
boolean = True <$ string "true" <|> False <$ string "false"

hook :: P Hook
hook = do
    pos <- getOffset
    k <- ident <* gap
    case k of
        "status" -> SetStatus <$> located status
        "action" -> Action <$> expr
        "add_labels" -> AddLabels <$> sepBy1 expr comma
        _ -> setOffset pos >> fail ("Unknown hook field " ++ T.unpack k)

field :: P Field
field = do
    pos <- getOffset
    k <- ident <* gap
    case k of
        "type" -> Type <$> expr
        "agent" -> Agent <$> expr
        "prompt" -> Prompt <$> expr
        "model" -> Model <$> expr
        "retry" -> Retry <$> L.decimal
        "projects" -> Projects <$> sepBy1 expr comma
        "on_failure" -> OnFailure <$> expr
        "on_start" -> OnStart <$> hook
        "on_complete" -> OnComplete <$> hook
        "merge_method" -> MergeMethod <$> expr
        "delete_branch" -> DeleteBranch <$> boolean
        "pull_main" -> PullMain <$> boolean
        "remove_worktree" -> RemoveWorktree <$> boolean
        _ -> setOffset pos >> fail ("Unknown scenario field " ++ T.unpack k)

transition :: P Transition
transition = Transition <$> sepBy (located condition) (try (spaces *> char '&' *> spaces))
    <*> (spaces *> string "->" *> spaces *> located status)
  where
    condition = (Forbidden <$ char '!' <|> pure Required) <*> (quoted <|> bare)
    bare = T.pack <$> some (notFollowedBy (string "->") *> satisfy valid)
    valid c = isAlphaNum c || c `elem` ("_/.-" :: String)

interval :: P Hours
interval = do
    h <- string "every" *> gap *> L.decimal <* char 'h'
    when (h == 0) (fail "Expected a positive interval")
    pure (Hours h)

scenario :: P a -> P (Located (Scenario a))
scenario header = indent 4 *> located body
  where
    body = do
        doc <- optional (located (T.intercalate "\n" <$> some docLine))
        off <- option False (True <$ try (string "disabled" <* gap))
        key <- ident <* char ':' <* spaces
        h <- header <* lineEnd
        fs <- many (indent 8 *> located field <* lineEnd)
        pure (Scenario key off doc h fs)
    docLine = string "##" *> optional (char ' ') *>
        takeWhileP Nothing (\c -> c /= '\n' && c /= '\r') <* (eol *> indent 4)

entry :: Int -> P Entry
entry n = indent n *> located pair
  where
    pair = do
        key <- quoted <|> takeWhile1P (Just "setting") (\c -> isAlphaNum c || c == '_' || c == '$')
        val <- (char ':' *> lineEnd *> (Object <$> some (entry (n+4))))
            <|> (gap *> value <* lineEnd)
        pure (key, val)

value :: P Value
value = StringValue <$> quoted
    <|> Environment <$> (string "env(" *> quoted <* char ')')
    <|> Array <$> between (char '[' *> space) (char ']')
        (sepBy (located value <* space) (char ',' *> space))
    <|> classify <$> takeWhile1P (Just "setting value") (\c -> isAlphaNum c || c == '_' || c == '-')
  where
    classify "true" = BooleanValue True
    classify "false" = BooleanValue False
    classify s = case reads (T.unpack s) of
        [(i,"")] -> IntegerValue i
        _ -> StringValue s

declaration :: P Declaration
declaration = (try (string "const" *> gap) *> constant)
    <|> (string "terminal:" *> spaces *> (Terminal <$> sepBy1 (located status) comma) <* lineEnd)
    <|> do
        key@(At _ section) <- located status <* char ':' <* lineEnd
        case section of
            Alias "statuses" -> Statuses <$> some (row mapping)
            Alias "defaults" -> Defaults <$> some (row field)
            Alias "schedule" -> Schedule <$> some (scenario interval)
            Alias "after_merge" -> AfterMerge <$> some (scenario (pure ()))
            Alias k | k `elem` settings -> Settings k <$> some (entry 4)
            _ -> Board key <$> some (scenario transition)
  where
    settings = ["settings","experimental","opencode","git","mcp_servers",
                "notify","matrica_board","locks","projects","sources"]
    row p = indent 4 *> located p <* lineEnd
    equals = spaces *> char '=' *> spaces
    mapping = (,) <$> ident <*> (equals *> quoted)
    constant = Constant <$> constantName <*> (equals *> quoted) <* lineEnd
