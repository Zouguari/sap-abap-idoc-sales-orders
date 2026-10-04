*&---------------------------------------------------------------------*
*& Report ZS46150_38_SO_LIST
*& Liste des commandes clients (VBAK) avec ALV et double-clic vers VA03
*&---------------------------------------------------------------------*
REPORT zs46150_38_so_list.

TABLES vbak.

*----------------------------------------------------------------------*
* Ecran de selection
*----------------------------------------------------------------------*
SELECT-OPTIONS: s_vbeln FOR vbak-vbeln,
                s_erdat FOR vbak-erdat,
                s_vkorg FOR vbak-vkorg,
                s_kunnr FOR vbak-kunnr.
PARAMETERS p_max TYPE i DEFAULT 50.

*----------------------------------------------------------------------*
* Types et donnees globales
*----------------------------------------------------------------------*
TYPES: BEGIN OF ty_order,
         vbeln TYPE vbak-vbeln,
         erdat TYPE vbak-erdat,
         auart TYPE vbak-auart,
         vkorg TYPE vbak-vkorg,
         vkbur TYPE vbak-vkbur,
         kunnr TYPE vbak-kunnr,
         netwr TYPE vbak-netwr,
         waerk TYPE vbak-waerk,
       END OF ty_order.

DATA gt_orders TYPE STANDARD TABLE OF ty_order WITH EMPTY KEY.

*----------------------------------------------------------------------*
* Gestionnaire d'evenements ALV
*----------------------------------------------------------------------*
CLASS lcl_handler DEFINITION.
  PUBLIC SECTION.
    CLASS-METHODS on_double_click
      FOR EVENT double_click OF cl_salv_events_table
      IMPORTING row column.
ENDCLASS.

CLASS lcl_handler IMPLEMENTATION.
  METHOD on_double_click.
    READ TABLE gt_orders INTO DATA(ls_order) INDEX row.
    IF sy-subrc = 0.
      SET PARAMETER ID 'AUN' FIELD ls_order-vbeln.
      CALL TRANSACTION 'VA03' AND SKIP FIRST SCREEN.
    ENDIF.
  ENDMETHOD.
ENDCLASS.

*----------------------------------------------------------------------*
* Traitement principal
*----------------------------------------------------------------------*
START-OF-SELECTION.

  SELECT vbeln, erdat, auart, vkorg, vkbur, kunnr, netwr, waerk
    FROM vbak
    WHERE vbeln IN @s_vbeln
      AND erdat IN @s_erdat
      AND vkorg IN @s_vkorg
      AND kunnr IN @s_kunnr
      AND vbtyp = 'C'
    ORDER BY erdat DESCENDING, vbeln DESCENDING
    INTO TABLE @gt_orders
    UP TO @p_max ROWS.

  IF gt_orders IS INITIAL.
    MESSAGE 'Aucune commande trouvee' TYPE 'S' DISPLAY LIKE 'W'.
    RETURN.
  ENDIF.

  TRY.
      cl_salv_table=>factory(
        IMPORTING r_salv_table = DATA(lo_alv)
        CHANGING  t_table      = gt_orders ).
    CATCH cx_salv_msg INTO DATA(lx_msg).
      MESSAGE lx_msg TYPE 'E'.
  ENDTRY.

  lo_alv->get_functions( )->set_all( abap_true ).
  lo_alv->get_columns( )->set_optimize( abap_true ).
  lo_alv->get_display_settings( )->set_striped_pattern( abap_true ).
  lo_alv->get_display_settings( )->set_list_header( 'Commandes clients' ).

  SET HANDLER lcl_handler=>on_double_click FOR lo_alv->get_event( ).

  lo_alv->display( ).
