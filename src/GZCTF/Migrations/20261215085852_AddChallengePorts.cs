using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace GZCTF.Migrations;

/// <inheritdoc />
public partial class _20261215085852_AddChallengePorts : Migration
{
    /// <inheritdoc />
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<int[]>(
            name: "AdditionalExposePorts",
            table: "GameChallenges",
            type: "integer[]",
            nullable: true);

        migrationBuilder.AddColumn<int[]>(
            name: "AdditionalExposePorts",
            table: "ExerciseChallenges",
            type: "integer[]",
            nullable: true);

        migrationBuilder.AddColumn<int[]>(
            name: "AdditionalPorts",
            table: "Containers",
            type: "integer[]",
            nullable: true);

        migrationBuilder.AddColumn<int[]>(
            name: "AdditionalPublicPorts",
            table: "Containers",
            type: "integer[]",
            nullable: true);
    }

    /// <inheritdoc />
    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropColumn(
            name: "AdditionalExposePorts",
            table: "GameChallenges");

        migrationBuilder.DropColumn(
            name: "AdditionalExposePorts",
            table: "ExerciseChallenges");

        migrationBuilder.DropColumn(
            name: "AdditionalPorts",
            table: "Containers");

        migrationBuilder.DropColumn(
            name: "AdditionalPublicPorts",
            table: "Containers");
    }
}
