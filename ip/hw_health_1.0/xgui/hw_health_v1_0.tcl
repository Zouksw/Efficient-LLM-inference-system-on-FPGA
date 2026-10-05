# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"
  #Adding Page
  set Page_0 [ipgui::add_page $IPINST -name "Page 0"]
  ipgui::add_param $IPINST -name "HB_DIV_BITS" -parent ${Page_0}
  ipgui::add_param $IPINST -name "ID_VALUE" -parent ${Page_0}


}

proc update_PARAM_VALUE.HB_DIV_BITS { PARAM_VALUE.HB_DIV_BITS } {
	# Procedure called to update HB_DIV_BITS when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.HB_DIV_BITS { PARAM_VALUE.HB_DIV_BITS } {
	# Procedure called to validate HB_DIV_BITS
	return true
}

proc update_PARAM_VALUE.ID_VALUE { PARAM_VALUE.ID_VALUE } {
	# Procedure called to update ID_VALUE when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.ID_VALUE { PARAM_VALUE.ID_VALUE } {
	# Procedure called to validate ID_VALUE
	return true
}


proc update_MODELPARAM_VALUE.ID_VALUE { MODELPARAM_VALUE.ID_VALUE PARAM_VALUE.ID_VALUE } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.ID_VALUE}] ${MODELPARAM_VALUE.ID_VALUE}
}

proc update_MODELPARAM_VALUE.HB_DIV_BITS { MODELPARAM_VALUE.HB_DIV_BITS PARAM_VALUE.HB_DIV_BITS } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.HB_DIV_BITS}] ${MODELPARAM_VALUE.HB_DIV_BITS}
}

