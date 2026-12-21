; VHDL textobjects (nvim-treesitter-textobjects ships none for VHDL).
; LazyVim wires these to mini.ai (vaf, vic, ...) and to ]f [f ]c [c ]a [a moves.

; f = process / function / procedure
(process_statement) @function.outer
(process_statement
  (sequential_block) @function.inner)
(subprogram_definition) @function.outer
(subprogram_definition
  (sequential_block) @function.inner)

; c = design units: entity, architecture, package (+ body)
(entity_declaration) @class.outer
(architecture_definition) @class.outer
(architecture_definition
  (concurrent_block) @class.inner)
(package_declaration) @class.outer
(package_definition) @class.outer

; o = block / conditional / loop (mini.ai's `o`)
(if_statement_block) @conditional.outer
(case_statement) @conditional.outer
(if_generate_statement) @conditional.outer
(case_generate_statement) @conditional.outer
(loop_statement) @loop.outer
(for_generate_statement) @loop.outer
(block_statement) @block.outer
(component_instantiation_statement) @block.outer

; a = one port/generic declaration, or one `formal => actual`
(interface_declaration) @parameter.outer
(interface_declaration) @parameter.inner
(association_element) @parameter.outer
(association_element) @parameter.inner

(line_comment) @comment.outer
(block_comment) @comment.outer
