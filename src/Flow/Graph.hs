{-# LANGUAGE OverloadedStrings #-}
module Flow.Graph (Format(..), options, graph, usage) where

import Data.Char (isControl, ord)
import Data.List (nub)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import Flow.AST
import Flow.Validate (alias)

data Format = Mermaid | Dot | Ascii | Svg deriving (Eq, Show)
data Options = Options
    { agents, labels, showDisabled, compact :: Bool
    , scenario :: Maybe Text
    }

usage :: String
usage = "oflow graph FILE|- [--format mermaid|dot|ascii|svg] [--agents] [--labels] [--show-disabled] [--compact] [--scenario NAME]"

options :: [String] -> Either String (Format, Options)
options = go Mermaid (Options False False False False Nothing)
  where
    go f o [] = Right (f,o)
    go f o ("--agents":xs) = go f o{agents=True} xs
    go f o ("--labels":xs) = go f o{labels=True} xs
    go f o ("--show-disabled":xs) = go f o{showDisabled=True} xs
    go f o ("--compact":xs) = go f o{compact=True} xs
    go f o ("--scenario":k:xs) = go f o{scenario=Just (T.pack k)} xs
    go _ o ("--format":k:xs) = case k of
        "mermaid" -> go Mermaid o xs
        "dot" -> go Dot o xs
        "ascii" -> go Ascii o xs
        "svg" -> go Svg o xs
        _ -> Left ("Unknown graph format " ++ k)
    go _ _ _ = Left usage

data Node = State Text | Event Text | Task Text Bool deriving (Eq,Ord)
data Edge = Edge Node Text Node Bool
data Rule = Rule Text Node (Maybe Node) Bool Text

caption :: Node -> Text
caption (State s) = s
caption (Event s) = s
caption (Task s _) = s

-- Graphs show declared targets, not transient on_start states or inferred outcomes.
project :: Options -> Workflow -> [Rule]
project opt (Workflow ds) = concatMap section ds
  where
    constants = [(k,v) | At _ (Constant k v) <- ds]
    names = [(v,alias k) | At _ (Statuses xs) <- ds, At _ (k,v) <- xs]
    status (At _ (Alias k)) = State k
    status (At _ (Exact v)) = State (maybe v id (lookup v names))
    resolve (Literal t) = t
    resolve (Reference k) = maybe ("$" <> k) id (lookup k constants)
    section (At _ (Board src xs)) =
        [rule s (status src) (Just (status dest)) ls |
            At _ s <- xs, let Transition ls dest = trigger s]
    section (At _ (Schedule xs)) =
        [rule s (Event ("every " <> T.pack (show h) <> "h")) Nothing [] |
            At _ s <- xs, let Hours h = trigger s]
    section (At _ (AfterMerge xs)) = [rule s (Event "after_merge") Nothing [] | At _ s <- xs]
    section _ = []
    rule s src dest ls = Rule (name s) src dest (disabled s) title
      where
        title = T.intercalate " / " ([name s] ++ who ++ guards ++ ["disabled" | disabled s])
        who = ["@" <> resolve a | agents opt, At _ (Agent a) <- fields s]
        guards = [T.intercalate " & " [condition l | At _ l <- ls] | labels opt, not (null ls)]
    condition (Required t) = t
    condition (Forbidden t) = "!" <> t

edges :: Options -> Rule -> [Edge]
edges opt (Rule _ src dest off title) = case dest of
    Nothing -> [Edge src "" task off]
    Just dst | compact opt -> [Edge src title dst off]
             | otherwise -> [Edge src "" task off, Edge task "" dst off]
  where task = Task title off

-- SVG uses the DOT backend and the CLI pipes its result to Graphviz.
graph :: Format -> Options -> Workflow -> Either String Text
graph fmt opt workflow
    | null selected = Left "No matching scenarios. Try --show-disabled or check the scenario name."
    | otherwise = Right (T.unlines output)
  where
    selected = [r | r@(Rule k _ _ off _) <- project opt workflow,
                    maybe (not off || showDisabled opt) (== k) (scenario opt)]
    links = concatMap (edges opt) selected
    nodes = nub (concat [[a,b] | Edge a _ b _ <- links])
    ids = M.fromList (zip nodes ["n" <> T.pack (show i) | i <- [0::Int ..]])
    nodeId n = ids M.! n
    output = case fmt of
        Mermaid -> "flowchart TD" : map mermaidNode nodes ++ map mermaidEdge links
        Ascii -> map ascii selected
        _ -> ["digraph Workflow {","  graph [rankdir=TB, bgcolor=\"white\", pad=0.3];",
              "  node [fontname=\"DejaVu Sans\", style=\"rounded,filled\", shape=box];",
              "  edge [fontname=\"DejaVu Sans\", fontsize=10, color=\"#64748b\"];"]
             ++ map dotNode nodes ++ map dotEdge links ++ ["}"]
    mermaidNode n = "  " <> nodeId n <> a <> "\"" <> safe (caption n) <> "\"" <> b
      where (a,b) = case n of
                State _ -> ("[","]")
                Event _ -> ("([","])")
                Task _ _ -> ("(",")")
    mermaidEdge (Edge a t b off) = "  " <> nodeId a <> arrow <> label <> nodeId b
      where
        arrow = if off then " -.->" else " -->"
        label = if T.null t then " " else "|\"" <> safe t <> "\"| "
    dotNode n = "  " <> nodeId n <> " [label=" <> quote (caption n) <> ", " <> attrs <> "];"
      where attrs = case n of
                State _ -> "fillcolor=\"#dbeafe\", color=\"#2563eb\""
                Event _ -> "shape=ellipse, fillcolor=\"#fef3c7\", color=\"#d97706\""
                Task _ True -> "fillcolor=\"#f1f5f9\", color=\"#94a3b8\""
                Task _ False -> "fillcolor=\"#dcfce7\", color=\"#16a34a\""
    dotEdge (Edge a t b off) = "  " <> nodeId a <> " -> " <> nodeId b <>
        " [label=" <> quote t <> (if off then ", style=dashed" else "") <> "];"
    ascii (Rule _ a b off t) = clean (caption a <> arrow <> body <> maybe "" ((arrow <>) . caption) b)
      where
        body = if compact opt then t else "[" <> t <> "]"
        arrow = if off then " ..> " else " --> "

clean :: Text -> Text
clean = T.map (\c -> if isControl c then ' ' else c)

quote :: Text -> Text
quote t = "\"" <> T.replace "\"" "\\\"" (T.replace "\\" "\\\\" (clean t)) <> "\""

-- Mermaid entity codes keep user labels out of the diagram grammar.
safe :: Text -> Text
safe = T.concatMap escape . clean
  where
    escape c | elem c ("\"#<>|&%{}\\" :: String) = "#" <> T.pack (show (ord c)) <> ";"
             | otherwise = T.singleton c
