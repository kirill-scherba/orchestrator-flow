{-# LANGUAGE OverloadedStrings #-}
module Flow.Encode (encodeFlow, environmentNames) where

import Data.Aeson (Encoding, toEncoding)
import qualified Data.Aeson.Encoding as E
import Data.Aeson.Key (fromText)
import qualified Data.ByteString.Lazy as B
import Data.List (nub)
import Data.Text (Text)
import qualified Data.Text as T
import Flow.AST
import Flow.Validate (Issue(..), alias, validate)

type Pairs = [(Text, Encoding)]

object :: Pairs -> Encoding
object = E.pairs . foldMap (\(k,v) -> E.pair (fromText k) v)

environmentNames :: Workflow -> [Text]
environmentNames (Workflow ds) = nub (concat [walk (Object es) | At _ (Settings _ es) <- ds])
  where
    walk (Object es) = concat [walk v | At _ (_,v) <- es]
    walk (Array vs) = concat [walk v | At _ v <- vs]
    walk (Environment k) = [k]
    walk _ = []

-- Build the entire document before returning any bytes. Aeson Series preserves
-- rule order, including transitions that share a source and target.
encodeFlow :: [(Text,Text)] -> Workflow -> Either [Issue] B.ByteString
encodeFlow env tree@(Workflow ds) = case validate tree of
    [] -> case traverse top ds of
        Left issue -> Left [issue]
        Right groups -> Right (E.encodingToLazyByteString (object (concat groups ++ scenarios)))
    issues -> Left issues
  where
    top (At p (Settings "settings" es)) = traverse (entry p) es
    top (At p (Settings k es)) = do
        v <- setting p (Object es)
        pure [(k,v)]
    top (At _ (Statuses xs)) = pure [("statuses",object [(k,E.text v) | At _ (k,v) <- xs])]
    top (At _ (Terminal xs)) = pure [("terminal_statuses", E.list status xs)]
    top _ = pure []

    entry _ (At p (k,v)) = (,) k <$> setting p v
    setting p (Environment k) = case lookup k env of
        Nothing -> Left (Issue p ("Missing environment variable " <> k))
        Just v -> pure (E.text v)
    setting p (Object es) = object <$> traverse (entry p) es
    setting _ (Array vs) = E.list id <$> traverse (\(At p v) -> setting p v) vs
    setting _ (StringValue v) = pure (E.text v)
    setting _ (IntegerValue v) = pure (toEncoding v)
    setting _ (BooleanValue v) = pure (E.bool v)

    names = [(alias k,v) | At _ (Statuses xs) <- ds, At _ (k,v) <- xs]
    constants = [(k,v) | At _ (Constant k v) <- ds]
    defaults = [f | At _ (Defaults fs) <- ds, At _ f <- fs]
    status (At _ (Exact v)) = E.text v
    status (At _ (Alias k)) = E.text (maybe k id (lookup k names))
    expr (Literal v) = E.text v
    expr (Reference k) = E.text (maybe k id (lookup k constants))

    scenarios = [("scenarios",object (concatMap rules ds))]
    rules (At _ (Board src xs)) = [rule s (board src (trigger s)) | At _ s <- xs]
    rules (At _ (Schedule xs)) = [rule s (schedule (trigger s)) | At _ s <- xs]
    rules (At _ (AfterMerge xs)) =
        [rule s [("trigger",object [("type",E.text "after_merge")])] | At _ s <- xs]
    rules _ = []

    board src (Transition ls dest) =
        [("trigger_status",status src),("next_status",status dest)]
        ++ labels "required_labels" [x | At _ (Required x) <- ls]
        ++ labels "without_labels" [x | At _ (Forbidden x) <- ls]
    labels k xs = [(k,toEncoding xs) | not (null xs)]
    schedule (Hours h) =
        [("trigger", object [("type",E.text "schedule"),
            ("schedule",object [("every",E.text (T.pack (show h) <> "h"))])])]

    rule s header = (name s,object $
        [("description",E.text v) | Just (At _ v) <- [description s]]
        ++ [("disable",E.bool True) | disabled s]
        ++ [("type",expr t) | Just t <- [effectiveType (fields s)]]
        ++ header ++ explicit
        ++ [(k,v) | (k,v) <- concatMap simple defaults, k `notElem` map fst explicit]
        ++ hooks "on_start" [h | OnStart h <- fs]
        ++ hooks "on_complete" [h | OnComplete h <- fs])
      where
        fs = [f | At _ f <- fields s]
        explicit = concatMap simple fs

    hooks k hs = [(k,object (map hook hs)) | not (null hs)]
    hook (SetStatus v) = ("status",status v)
    hook (Action v) = ("action",expr v)
    hook (AddLabels vs) = ("add_labels",E.list expr vs)

    simple f = case f of
        Type _ -> []
        OnStart _ -> []
        OnComplete _ -> []
        Agent v -> [("agent",expr v)]
        Model v -> [("model",expr v)]
        Prompt v -> [("prompt",expr v)]
        Projects vs -> [("projects",E.list expr vs)]
        Retry v -> [("retry",toEncoding v)]
        OnFailure v -> [("on_failure",expr v)]
        MergeMethod v -> [("merge_method",expr v)]
        DeleteBranch v -> [("delete_branch",E.bool v)]
        PullMain v -> [("pull_main",E.bool v)]
        RemoveWorktree v -> [("remove_worktree",E.bool v)]
