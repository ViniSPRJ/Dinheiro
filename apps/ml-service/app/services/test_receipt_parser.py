"""
Plain assert-based self-check for parse_receipt_fields -- no pytest dependency
needed. Run directly: python3 app/services/test_receipt_parser.py
"""
from app.services.receipt_parser import parse_receipt_fields


def test_extracts_total_date_and_merchant_from_a_typical_receipt():
    raw_text = (
        "SUPERMERCADO BOM PRECO LTDA\n"
        "CNPJ: 12.345.678/0001-90\n"
        "DATA: 15/06/2026\n"
        "ITEM 1 ............ 10,00\n"
        "ITEM 2 ............ 25,50\n"
        "TOTAL: R$ 35,50\n"
    )
    fields = parse_receipt_fields(raw_text)
    assert fields["amount"] == 35.50, fields
    assert fields["date"] == "2026-06-15", fields
    assert fields["merchant"] == "SUPERMERCADO BOM PRECO LTDA", fields


def test_reads_valor_total_after_subtotal():
    raw_text = "FARMACIA SAUDE\nSUBTOTAL: 12,00\nVALOR TOTAL: 18,90\n"
    fields = parse_receipt_fields(raw_text)
    assert fields["amount"] == 18.90, fields


def test_returns_none_fields_for_unparseable_text():
    fields = parse_receipt_fields("###\n123\n")
    assert fields["amount"] is None
    assert fields["date"] is None
    assert fields["merchant"] is None


def test_decimal_separators():
    for text, expected in [
        ("12,34 EUR", None), ("€ 12,34", None), ("12,34\nGBP 2", None), ("BRL 5,70", 5.70),
        ("12,34abc", None), ("-12,34", None), ("10,00 TOTAL 8,00", None),
        ("12.34", 12.34), ("US$ 1,234.50", None), ("1,234.50", 1234.50), ("R$ 1.234,50", 1234.50),
        ("12,3", 12.3), ("USD 12.00", None), ("R$ 100,00\nTOTAL US$ 120.00", None), ("1.234", None), ("1,234", None),
        ("R$ 1\u00a0234,50", 1234.50), ("1 234 567,89", 1234567.89),
        ("1\u202f234.56", 1234.56), ("1 23,45", None), ("12..45", None), ("1,00.25", None), ("9" * 400, None)
    ]:
        assert parse_receipt_fields("TOTAL: " + text)["amount"] == expected, text


def test_subtotal_alone_without_value_is_none():
    fields = parse_receipt_fields("FARMACIA SAUDE\nSUBTOTAL:\n")
    assert fields["amount"] is None, fields


def test_subtotal_is_not_the_total_when_discount_and_total_present():
    raw_text = "SUBTOTAL: 100,00\nDESCONTO: 15,00\nTOTAL: 85,00\n"
    fields = parse_receipt_fields(raw_text)
    assert fields["amount"] == 85.00, fields


def test_sub_total_variants_are_not_totals():
    for text in ["SUBTOTAL: 10,00\n", "SUB TOTAL: 10,00\n", "SUB-TOTAL: 10,00\n"]:
        fields = parse_receipt_fields(text)
        assert fields["amount"] is None, (text, fields)


def test_distinct_total_values_are_ambiguous_and_return_none():
    fields = parse_receipt_fields("TOTAL: 12,00\nVALOR TOTAL: 18,90\n")
    assert fields["amount"] is None, fields


def test_separator_and_tendered_amount():
    for text in ["TOTAL-R$ 85,00", "TOTAL - R$ 85,00", "TOTAL: R$ 85,00\nVALOR RECEBIDO: R$ 100,00"]:
        assert parse_receipt_fields(text)["amount"] == 85.0, text


def test_equal_total_values_return_the_value():
    fields = parse_receipt_fields("TOTAL: 10,00\nVALOR TOTAL: 10,00\n")
    assert fields["amount"] == 10.00, fields


def test_valid_total_with_ambiguous_second_total_returns_none():
    fields = parse_receipt_fields("TOTAL: 10,00\nTOTAL: 1.234\n")
    assert fields["amount"] is None, fields


def test_dates_with_three_or_five_digit_year_are_rejected():
    for text in ["DATA: 15/06/12/26", "DATA: 15/06/20/266", "DATA: 15/06/202\n", "DATA: 15/06/20266\n"]:
        fields = parse_receipt_fields(text)
        assert fields["date"] is None, (text, fields)


def test_valid_day_with_two_or_four_digit_year():
    fields = parse_receipt_fields("DATA: 15/06/26\n")
    assert fields["date"] == "2026-06-15", fields
    fields = parse_receipt_fields("DATA: 15/06/2026\n")
    assert fields["date"] == "2026-06-15", fields


if __name__ == "__main__":
    test_decimal_separators()
    test_extracts_total_date_and_merchant_from_a_typical_receipt()
    test_reads_valor_total_after_subtotal()
    test_returns_none_fields_for_unparseable_text()
    test_subtotal_alone_without_value_is_none()
    test_subtotal_is_not_the_total_when_discount_and_total_present()
    test_sub_total_variants_are_not_totals()
    test_distinct_total_values_are_ambiguous_and_return_none()
    test_separator_and_tendered_amount()
    test_equal_total_values_return_the_value()
    test_valid_total_with_ambiguous_second_total_returns_none()
    test_dates_with_three_or_five_digit_year_are_rejected()
    test_valid_day_with_two_or_four_digit_year()
    print("OK: all receipt_parser self-checks passed")
