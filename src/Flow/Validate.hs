{-# LANGUAGE OverloadedStrings #-}
module Flow.Validate (Issue(..), alias, validate, renderIssue) where

import Data.Char (toUpper)
import Data.List (sortOn)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import Flow.AST

data Issue = Issue Span Text deriving (Eq, Show)

renderIssue :: FilePath -> Text -> Issue -> String
renderIssue path source (Issue pos msg) =
    path ++ ":" ++ show row ++ ":" ++ show col ++ ": " ++ T.unpack msg
  where
    prefix = T.take (startOffset pos) source
    row = 1 + T.count "\n" prefix
    col = 1 + T.length (T.takeWhileEnd (/= '\n') prefix)

duplicates :: Text -> [(Span, Text)] -> [Issue]
duplicates kind = go M.empty
  where
    go _ [] = []
    go seen ((p,k):xs)
        | M.member k seen = Issue p ("Duplicate " <> kind <> " '" <> k <> "'") : go seen xs
        | otherwise = go (M.insert k () seen) xs

alias :: Text -> Text
alias = T.concat . map capitalize . T.splitOn "_"
  where
    capitalize t = case T.uncons t of
        Nothing -> ""
        Just (c,cs) -> T.cons (toUpper c) cs

-- Offer a correction only for a unique single-character edit.
near :: Text -> Text -> Bool
near a b = case T.commonPrefixes a b of
    Nothing -> edit a b
    Just (_,x,y) -> edit x y
  where
    edit x y = T.drop 1 x == y || T.drop 1 y == x || T.drop 1 x == T.drop 1 y

validate :: Workflow -> [Issue]
validate (Workflow ds) = sortOn (\(Issue p _) -> startOffset p) $ concat
    [ duplicates "section" sections
    , duplicates "constant" constants
    , duplicates "status alias" aliases
    , duplicates "scenario" [(p,k) | (p,k,_) <- rules]
    , concat [checkFields fs | (_,_,fs) <- rules]
    , concatMap checkDeclaration ds
    ]
  where
    aliases = [(p,alias k) | At _ (Statuses pairs) <- ds, At p (k,_) <- pairs]
    constants = [(p,k) | At p (Constant k _) <- ds]
    sections = [(p,k) | At p d <- ds, Just k <- [section d]]
    section (Constant _ _) = Nothing
    section (Settings k _) = Just k
    section (Statuses _) = Just "statuses"
    section (Terminal _) = Just "terminal"
    section (Defaults _) = Just "defaults"
    section (Schedule _) = Just "schedule"
    section (AfterMerge _) = Just "after_merge"
    section (Board (At _ (Alias k)) _) = Just k
    section (Board (At _ (Exact k)) _) = Just (T.pack (show k))

    rules = concatMap collect ds
    collect (At _ (Board _ xs)) = map common xs
    collect (At _ (Schedule xs)) = map common xs
    collect (At _ (AfterMerge xs)) = map common xs
    collect _ = []
    common (At p s) = (p,name s,fields s)

    checkDeclaration (At _ d) = case d of
        Settings "settings" es -> entries es ++
            [Issue p ("Reserved root key " <> k) | At p (k,_) <- es,
                k `elem` ["scenarios","statuses","terminal_statuses","git","experimental",
                          "opencode","mcp_servers","notify","matrica_board","locks","projects","sources"]]
        Settings _ es -> entries es
        Defaults fs -> checkFields fs ++
            [Issue p ("Invalid default '" <> key f <> "'") |
                At p f <- fs, key f `notElem` ["retry","on_failure"]]
        Board src xs -> checkStatus src ++ concat
            [checkStatus (target t) ++ checkLabels (conditions t) |
                At _ s <- xs, let t = trigger s]
        _ -> [] -- Unmapped terminal names are literal board names.

    entries es = duplicates "setting" [(p,k) | At p (k,_) <- es] ++
        concat [nested v | At _ (_,v) <- es]
    nested (Object es) = entries es
    nested (Array xs) = concat [nested v | At _ v <- xs]
    nested _ = []

    checkStatus (At p (Alias k)) = unknown p "status" k (map snd aliases)
    checkStatus (At _ (Exact _)) = []
    unknown p kind k known
        | k `elem` known = []
        | otherwise = [Issue p ("Unknown " <> kind <> " '" <> k <> "'" <> hint)]
      where
        hint = case filter (near k) known of
            [v] -> ". Did you mean '" <> v <> "'?"
            _ -> ""

    checkFields fs = duplicates "field" [(p,key f) | At p f <- fs] ++
        concat [checkField p f | At p f <- fs]
    checkField p f = case f of
        OnStart h -> checkHook p h
        OnComplete h -> checkHook p h
        Projects xs -> concatMap (ref p) xs
        Type x -> ref p x
        Agent x -> ref p x
        Model x -> ref p x
        Prompt x -> ref p x
        OnFailure x -> ref p x
        MergeMethod x -> ref p x
        _ -> []
    checkHook _ (SetStatus s) = checkStatus s
    checkHook p (Action x) = ref p x
    checkHook p (AddLabels xs) = concatMap (ref p) xs
    ref p (Reference k) = unknown p "constant" k (map snd constants)
    ref _ (Literal _) = []

checkLabels :: [Located Label] -> [Issue]
checkLabels = go M.empty
  where
    go _ [] = []
    go seen (At p l:ls) =
        let k = case l of
                Required x -> x
                Forbidden x -> x
            rest = go (M.insert k l seen) ls
        in case M.lookup k seen of
            Just old | old /= l -> Issue p ("Label '" <> k <> "' is both required and forbidden") : rest
            _ -> rest

key :: Field -> Text
key f = case f of
    Type _ -> "type"
    Agent _ -> "agent"
    Model _ -> "model"
    Prompt _ -> "prompt"
    Projects _ -> "projects"
    Retry _ -> "retry"
    OnFailure _ -> "on_failure"
    OnStart h -> "on_start " <> hookKey h
    OnComplete h -> "on_complete " <> hookKey h
    MergeMethod _ -> "merge_method"
    DeleteBranch _ -> "delete_branch"
    PullMain _ -> "pull_main"
    RemoveWorktree _ -> "remove_worktree"
  where
    hookKey (SetStatus _) = "status"
    hookKey (Action _) = "action"
    hookKey (AddLabels _) = "add_labels"
