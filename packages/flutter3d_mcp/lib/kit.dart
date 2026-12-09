/// What every flutter3d MCP server shares.
///
/// **One arrangement, written once.** The level editor's, the modeller's, the
/// renderer's and the simulation's servers each wrote the same forty lines —
/// a pair of a tool and its handler, a loop registering them, a function
/// turning an answer into a result — with four names for the pair, two shapes
/// of answer both called `Answer`, and a loopback transport only one of them
/// had. They differ in what their tools do; everything here is what they are.
library;

// The tools' contract, from the plugin API (`tools.dart`).
export 'package:flutter3d_plugin_api/tools.dart'
    show
        McpToolRegistry,
        McpTools,
        ProjectTool,
        ProjectToolRun,
        SessionToolCall,
        ToolAudio,
        ToolCall,
        ToolContent,
        ToolHints,
        ToolImage,
        ToolOtherContent,
        ToolResource,
        ToolResourceLink,
        ToolResult,
        ToolSpec,
        ToolText;

export 'src/kit/answers.dart';
export 'src/kit/argument_check.dart';
export 'src/kit/import_settings.dart';
export 'src/kit/loopback_http.dart';
export 'src/kit/project_root.dart';
export 'src/kit/project_server.dart';
export 'src/kit/tool_table.dart';
