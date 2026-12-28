package uz.wordbattle.match;

/**
 * What brought the sides of a duel together, as far as the rating is concerned:
 * where somebody could have picked whom they were going to beat, only so many a
 * day count for each player — see {@link RatedDuels}.
 */
public enum DuelOrigin {

    /** The queue, or a bracket of the administrators' or the server's own. */
    DRAWN,

    /** One of the two asked the other for it; in 2v2, there are friends on both sides of the board. */
    FRIENDS,

    /** A bracket that a player made and chose the entrants of, or opened to whoever came. */
    PLAYERS_TOURNAMENT
}
