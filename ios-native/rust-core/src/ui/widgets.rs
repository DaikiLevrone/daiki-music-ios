#[derive(Clone, Copy, Debug, PartialEq)]
pub enum RowPick {
    /// The row joins the picks, or leaves them (Ctrl-click, or any click while picking).
    Toggle,
    /// The rows from the last one picked to this one (Shift-click).
    Range,
    /// The row alone, as in a file list: Double-click to play's single click.
    Only,
}